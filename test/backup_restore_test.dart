import 'dart:io';
import 'dart:typed_data';

import 'package:accounting/app/bootstrap/app.dart';
import 'package:accounting/app/router/app_router.dart';
import 'package:accounting/core/database/ledger_database.dart';
import 'package:accounting/core/security/backup_envelope.dart';
import 'package:accounting/features/backup/application/backup_actions.dart';
import 'package:accounting/features/backup/data/ledger_backups.dart';
import 'package:accounting/features/ledger/data/drift_ledger_repository.dart';
import 'package:accounting/features/security/application/privacy_controller.dart';
import 'package:accounting/features/sync/domain/cloud_profile.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/ledger_fixture.dart';

void main() {
  late Directory folder;
  File file(String name) => File.fromUri(folder.uri.resolve(name));

  setUp(
    () async =>
        folder = await Directory.systemTemp.createTemp('accounting-backup-qa-'),
  );
  tearDown(() => folder.delete(recursive: true));

  testWidgets('clear local ledgers is blocked while WebDAV is configured', (
    tester,
  ) async {
    final profile = CloudProfile(
      address: 'https://example.invalid/qa/',
      user: 'synthetic',
      appPassword: 'synthetic',
      space: 'qa',
      encrypted: false,
      recovery: null,
      wifiOnly: false,
      autoBackup: false,
      autoSync: true,
      attachments: false,
    );
    final platform = tester.binding.defaultBinaryMessenger;
    platform.setMockMethodCallHandler(securityChannel, (call) async {
      return call.method == 'cloudProfile' ? profile.encode() : null;
    });
    addTearDown(() => platform.setMockMethodCallHandler(securityChannel, null));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          backupHistoryProvider.overrideWith((ref) async => []),
          initialLocationProvider.overrideWithValue('/backups'),
        ],
        child: const AccountingApp(locale: Locale('en')),
      ),
    );
    await tester.pumpAndSettle();
    final clear = find.text('Clear local ledgers');
    await tester.ensureVisible(clear);
    await tester.tap(clear);
    await tester.pumpAndSettle();
    expect(find.textContaining('Disconnect WebDAV'), findsOneWidget);
    expect(find.textContaining('Clear all ledgers'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  test('authenticated backup opens on another location and rejects wrong passwords and edits', () async {
    const passphrase = 'Synthetic test phrase 22';
    final bytes = Uint8List.fromList(List.generate(780000, (i) => i % 251));
    final original = await file('payload').writeAsBytes(bytes);
    final first = file('first.afb');
    final second = file('second.afb');
    final restored = file('restored');
    await packBackup(original, first, password: passphrase);
    await packBackup(original, second, password: passphrase);
    expect(await encryptedBackup(first), isTrue);
    expect(
      (await first.readAsBytes()).sublist(17, 41),
      isNot((await second.readAsBytes()).sublist(17, 41)),
    );
    await expectLater(
      unpackBackup(first, restored, password: 'Different synthetic phrase'),
      throwsA(anything),
    );
    expect(await restored.exists(), isFalse);
    await unpackBackup(first, restored, password: passphrase);
    expect(await restored.readAsBytes(), bytes);
    await restored.delete();

    final tampered = await first.readAsBytes();
    tampered[300000] ^= 128;
    await file('tampered.afb').writeAsBytes(tampered);
    await expectLater(
      unpackBackup(file('tampered.afb'), restored, password: passphrase),
      throwsA(anything),
    );
    expect(await restored.exists(), isFalse);
    await file('short.afb')
        .writeAsBytes(tampered.sublist(0, tampered.length - 16));
    await expectLater(
      unpackBackup(file('short.afb'), restored, password: passphrase),
      throwsFormatException,
    );
    expect(await restored.exists(), isFalse);
  });

  test('full replacement preserves the receiving identity and previous WAL state in safety history', () async {
    final source = await folder.createTemp('source-');
    final sourceDb = LedgerDatabase.open(
      File.fromUri(source.uri.resolve('ledger.sqlite')),
    );
    addTearDown(sourceDb.close);
    final original = await LedgerFixture.create(sourceDb);
    final bill = await original.post(original.expense(500));
    await original.repo.markReimbursement(bill);
    final savedVersion = (await original.repo.find(bill.id))!.version;
    await original.repo.addAttachment(bill.id, (
      image: Uint8List.fromList([3, 4, 5]),
      thumbnail: Uint8List.fromList([6]),
    ));
    final box = await LedgerBackups(source, sourceDb).create();

    final current = await folder.createTemp('current-');
    final currentDb = LedgerDatabase.open(
      File.fromUri(current.uri.resolve('ledger.sqlite')),
    );
    addTearDown(currentDb.close);
    final prior = await LedgerFixture.create(currentDb);
    final priorBill = await prior.post(prior.expense(1700));
    final device = await prior.repo.outbox.localDeviceId();
    final backups = LedgerBackups(current, currentDb);

    await backups.restore(box);
    expect(await prior.repo.outbox.localDeviceId(), device);
    expect(await prior.repo.find(priorBill.id), isNull);
    expect((await prior.repo.find(bill.id))!.version, savedVersion);
    expect((await prior.repo.reimbursement(bill.id))!.remainingMinor, 500);
    expect((await prior.repo.attachments(bill.id)).single.thumbnail, [6]);
    expect(await prior.repo.checkIntegrity(), isEmpty);
    final safety = (await backups.history()).single;
    expect(safety.kind, 'safety');
    await backups.restore(safety.file);
    expect((await prior.repo.find(priorBill.id))!.version, priorBill.version);
    expect(await prior.repo.find(bill.id), isNull);
    await backups.clear();
    expect(await prior.repo.bookProfiles(), isEmpty);
    expect(
      (await backups.history()).where((record) => record.kind == 'safety'),
      hasLength(3),
    );
  });

  test(
    'automatic backup can use plaintext and still respects its daily interval',
    () async {
      final db = LedgerDatabase.open(file('ledger.sqlite'));
      addTearDown(db.close);
      final fixture = await LedgerFixture.create(db);
      await fixture.post(fixture.expense(500));
      final backups = LedgerBackups(folder, db);
      expect(await backups.runAutomatic(null), isTrue);
      final item = (await backups.history()).single;
      expect(item.kind, 'auto');
      expect(item.encrypted, isFalse);
      expect(await backups.runAutomatic(null), isFalse);
      expect(await backups.nextAutomatic(), isPositive);
    },
  );

  test(
    'restore failure inside the live write transaction keeps the old ledger',
    () async {
      final source = await folder.createTemp('source-');
      final sourceDb = LedgerDatabase.open(
        File.fromUri(source.uri.resolve('ledger.sqlite')),
      );
      addTearDown(sourceDb.close);
      final incoming = await LedgerFixture.create(sourceDb);
      final next = await incoming.post(incoming.expense(300));
      final backup = await LedgerBackups(source, sourceDb).create();

      final db = LedgerDatabase.open(file('ledger.sqlite'));
      addTearDown(db.close);
      final prior = await LedgerFixture.create(db);
      final bill = await prior.post(prior.expense(600));
      await db.customStatement("""
      CREATE TRIGGER reject_restored_bill BEFORE INSERT ON transactions
      BEGIN SELECT RAISE(ABORT, 'injected test error'); END
    """);
      final backups = LedgerBackups(folder, db);
      await expectLater(backups.restore(backup), throwsA(anything));
      expect(await prior.repo.find(next.id), isNull);
      expect((await prior.repo.find(bill.id))!.version, bill.version);
      expect((await backups.history()).single.kind, 'safety');
      expect(await prior.repo.checkIntegrity(), isEmpty);
    },
  );
}
