import 'dart:io';

import 'package:accounting/core/database/ledger_database.dart';
import 'package:accounting/features/backup/data/ledger_backups.dart';
import 'package:accounting/features/ledger/application/ledger_view_models.dart';
import 'package:accounting/features/ledger/data/drift_ledger_repository.dart';
import 'package:accounting/features/ledger/domain/ledger_management.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:cryptography/cryptography.dart'
    show SecretBoxAuthenticationError;

import 'synthetic_ledger.dart';

void main() {
  test('100,000 synthetic transactions survive paging, edits and encrypted migration', () async {
    final root = await Directory.systemTemp.createTemp('accounting-stress-');
    final source = await root.createTemp('source-');
    final target = await root.createTemp('target-');
    final sourceFile = File.fromUri(source.uri.resolve('ledger.sqlite'));
    final targetFile = File.fromUri(target.uri.resolve('ledger.sqlite'));
    final db = LedgerDatabase.open(sourceFile);
    final restoredDb = LedgerDatabase.open(targetFile);
    const passphrase = 'synthetic-release-test-data';
    final amount = BigInt.from(2980);
    final total = amount * BigInt.from(syntheticLedgerCount);
    try {
      await _time('seed and integrity', () => seedSyntheticLedger(db));
      final repo = DriftLedgerRepository(db);
      final book = (await repo.openCatalog(defaultCatalog('zh'))).book;
      final wallet = (await repo.wallets(book.id)).first.account;
      final first = await _time('traverse every page', () async {
        TransactionCursor? cursor;
        TransactionSummary? newest;
        var count = 0;
        while (true) {
          final page = await repo.list(book.id, before: cursor, limit: 200);
          if (page.isEmpty) break;
          newest ??= page.first;
          for (final item in page) {
            final expected = (++count).toString().padLeft(6, '0');
            expect(item.cursor.id, 'bench-$expected');
            expect(item.amount!.minor.abs(), 2980);
          }
          cursor = page.last.cursor;
        }
        expect(count, syntheticLedgerCount);
        return newest!;
      });
      expect((await repo.totals(book.id)).expense, total);
      expect((await repo.balance(wallet.id)).minor, -total);
      expect(
        (await repo.searchActivity(const ActivityFilter(text: '合成样本 100000')))
            .single
            .entry
            .cursor
            .id,
        'bench-100000',
      );
      final deleted = await repo.delete(
        first.cursor.id,
        expectedVersion: first.version,
      );
      expect((await repo.totals(book.id)).expense, total - amount);
      await repo.restore(deleted.id, expectedVersion: deleted.version);
      expect((await repo.totals(book.id)).expense, total);

      final backups = LedgerBackups(source, db);
      final archive = await _time(
        'encrypted backup',
        () => backups.create(password: passphrase),
      );
      final destination = DriftLedgerRepository(restoredDb);
      final original = (await destination.openCatalog(defaultCatalog('en')))
          .book;
      final restore = LedgerBackups(target, restoredDb);
      await expectLater(
        restore.restore(archive, password: 'wrong-synthetic-password'),
        throwsA(isA<SecretBoxAuthenticationError>()),
      );
      expect(
        (await destination.openCatalog(defaultCatalog('en'))).book.id,
        original.id,
      );
      await _time(
        'restore on a second database',
        () => restore.restore(archive, password: passphrase),
      );
      final migrated = (await destination.openCatalog(defaultCatalog('en')))
          .book;
      expect(migrated.id, book.id);
      expect((await destination.totals(migrated.id)).expense, total);
      expect((await destination.balance(wallet.id)).minor, -total);
      expect(
        (await restoredDb.one('SELECT COUNT(*) AS n FROM transactions'))!
            .read<int>('n'),
        syntheticLedgerCount,
      );
      expect(await destination.checkIntegrity(), isEmpty);
      expect((await restore.history()).single.kind, 'safety');
      stdout.writeln('Synthetic archive bytes: ${await archive.length()}');
    } finally {
      await restoredDb.close();
      await db.close();
      await root.delete(recursive: true);
    }
  }, timeout: const Timeout(Duration(minutes: 5)));
}

Future<T> _time<T>(String operation, Future<T> Function() callback) async {
  final clock = Stopwatch()..start();
  final result = await callback();
  stdout.writeln('$operation: ${clock.elapsedMilliseconds} ms');
  return result;
}
