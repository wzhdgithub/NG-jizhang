import 'dart:io';

import 'package:accounting/app/bootstrap/app.dart';
import 'package:accounting/app/bootstrap/ledger_storage.dart';
import 'package:accounting/app/router/app_router.dart';
import 'package:accounting/app/theme/visual_settings.dart';
import 'package:accounting/core/database/ledger_database.dart';
import 'package:accounting/features/backup/application/backup_actions.dart';
import 'package:accounting/features/backup/data/ledger_backups.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import '../test/support/ledger_fixture.dart';
import 'support/device_screen.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Android restores an encrypted book and keeps the prior state', (
    tester,
  ) async {
    const restorePassword = 'Synthetic backup phrase 07';
    final parent = await androidLedgerDirectory();
    final directory = await parent.createTemp('phase07-test-');
    final db = LedgerDatabase.open(
      File.fromUri(directory.uri.resolve('ledger.sqlite')),
    );
    final backups = LedgerBackups(directory, db);
    final screen = DeviceScreen(tester);

    try {
      final ledger = await LedgerFixture.create(db);
      final original = await ledger.post(ledger.expense(1200));
      await backups.create(password: restorePassword);
      final later = await ledger.post(ledger.expense(900));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ledgerDatabaseProvider.overrideWithValue(db),
            privateDataDirectoryProvider.overrideWith((ref) async => directory),
            initialLocationProvider.overrideWithValue('/backups'),
            deviceAppearanceProvider.overrideWith(
              (ref) async => (accent: null, lowMemory: true),
            ),
          ],
          child: const AccountingApp(locale: Locale('zh')),
        ),
      );

      await screen.tap(find.text('手动备份 · 加密备份'));
      await screen.tap(find.text('恢复完整备份').last);
      await screen.see(find.byType(EditableText));
      await tester.enterText(find.byType(EditableText), restorePassword);
      await screen.tap(find.text('确定').last);
      await screen.tap(find.text('恢复完整备份').last);

      final completed = find.text('备份已恢复。');
      final watch = Stopwatch()..start();
      while (completed.evaluate().isEmpty &&
          watch.elapsed < const Duration(seconds: 45)) {
        await tester.pump(const Duration(milliseconds: 100));
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      expect(completed, findsOneWidget);
      expect(await ledger.repo.find(original.id), isNotNull);
      expect(await ledger.repo.find(later.id), isNull);
      final safety = (await backups.history()).singleWhere(
        (item) => item.kind == 'safety',
      );
      await backups.restore(safety.file);
      expect(await ledger.repo.find(later.id), isNotNull);
      expect(await ledger.repo.checkIntegrity(), isEmpty);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await db.close();
      await directory.delete(recursive: true);
    }
  });
}
