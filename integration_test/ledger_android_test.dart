import 'dart:io';

import 'package:accounting/app/bootstrap/ledger_storage.dart';
import 'package:accounting/core/database/ledger_database.dart';
import 'package:accounting/features/ledger/data/drift_ledger_repository.dart';
import 'package:accounting/features/ledger/domain/ledger.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import '../test/support/ledger_fixture.dart';
import '../test/support/legacy_ledger_fixture.dart';

Future<void> _withPrivateFile(Future<void> Function(File) test) async {
  final parent = await androidLedgerDirectory();
  final sandbox = await parent.createTemp('stage02-test-');
  try {
    await test(File.fromUri(sandbox.uri.resolve('test.sqlite')));
  } finally {
    await sandbox.delete(recursive: true);
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'Android private SQLite stores and reopens a balanced synthetic bill',
    (tester) async {
      await _withPrivateFile((file) async {
        final db = LedgerDatabase.open(file);
        final container = ProviderContainer(
          overrides: [ledgerDatabaseProvider.overrideWithValue(db)],
        );
        late LedgerTransaction posted;
        try {
          await container.read(ledgerStorageReadyProvider.future);
          final fixture = await LedgerFixture.create(db);
          final repository = container.read(ledgerRepositoryProvider);
          posted = await repository.post(
            bookId: fixture.book.id,
            draft: fixture.expense(125),
            occurredAt: LedgerFixture.at,
            source: (type: 'synthetic-test', key: 'android'),
          );
          expect(
            (await repository.balance(fixture.cash.id)).minor,
            -BigInt.from(125),
          );
          expect(await repository.checkIntegrity(), isEmpty);
        } finally {
          container.dispose();
          await db.close();
        }

        final reopened = LedgerDatabase.open(file);
        try {
          final repo = DriftLedgerRepository(reopened);
          final entry = (await repo.find(posted.id))!;
          expect(entry.plan.kind, TransactionKind.expense);
          expect(entry.plan.postings.map((posting) => posting.bookMinor), [
            -125,
            125,
          ]);
          expect(entry.source?.key, 'android');
          expect((await repo.outbox.pending()).single.version, entry.version);
          expect(await repo.checkIntegrity(), isEmpty);
        } finally {
          await reopened.close();
        }
      });
    },
  );

  testWidgets(
    'Android migrates a private v1 ledger with its original version and outbox',
    (tester) async {
      await _withPrivateFile((file) async {
        final legacy = LegacyLedgerDatabase(file);
        try {
          await writeLegacyLedger(legacy);
        } finally {
          await legacy.close();
        }
        final database = LedgerDatabase.open(file);
        try {
          final repo = DriftLedgerRepository(database);
          expect(
            (await database.one('PRAGMA user_version'))!
                .read<int>('user_version'),
            10,
          );
          expect((await repo.find('v1-bill'))!.version, 'v1-revision');
          expect((await repo.balance('v1-cash')).minor, -BigInt.from(125));
          expect((await repo.outbox.pending()).single.id, 'v1-operation');
          expect(await repo.checkIntegrity(), isEmpty);
        } finally {
          await database.close();
        }
      });
    },
  );
}
