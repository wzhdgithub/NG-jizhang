import 'dart:io';

import 'package:accounting/core/database/ledger_database.dart';
import 'package:accounting/features/ledger/data/drift_ledger_repository.dart';
import 'package:accounting/features/ledger/domain/ledger.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/ledger_fixture.dart';

void main() {
  test(
    'an outbox fault rolls back the header, entries, splits, source and device',
    () async {
      final db = LedgerDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final f = await LedgerFixture.create(db);
      const source = (type: 'synthetic-import', key: 'retry-after-rollback');
      await db.customStatement('''
      CREATE TRIGGER fail_outbox BEFORE INSERT ON sync_outbox
      BEGIN SELECT RAISE(ABORT, 'Injected QA failure'); END
      ''');

      await expectLater(
        f.post(f.expense(450), source: source),
        throwsA(anything),
      );
      expect(await f.repo.list(f.book.id), isEmpty);
      for (final table in [
        'transaction_entries',
        'transaction_splits',
        'transaction_sources',
        'sync_devices',
        'sync_outbox',
      ]) {
        expect(await db.rows('SELECT * FROM $table'), isEmpty, reason: table);
      }
      expect((await f.repo.balance(f.cash.id)).minor, BigInt.zero);

      await db.customStatement('DROP TRIGGER fail_outbox');
      final expense = await f.post(f.expense(450), source: source);
      expect((await f.repo.balance(f.cash.id)).minor, -BigInt.from(450));
      expect((await f.repo.outbox.pending()).single.transactionId, expense.id);
    },
  );

  test(
    'write faults during an edit preserve the old aggregate and version',
    () async {
      final db = LedgerDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final f = await LedgerFixture.create(db);
      final posted = await f.post(f.expense(400));
      await db.customStatement('''
      CREATE TRIGGER fail_outbox BEFORE INSERT ON sync_outbox
      BEGIN SELECT RAISE(ABORT, 'Injected QA failure'); END
      ''');
      await expectLater(
        f.repo.replace(
          id: posted.id,
          expectedVersion: posted.version,
          draft: f.expense(900, account: f.card),
          occurredAt: LedgerFixture.at,
        ),
        throwsA(anything),
      );
      final stored = (await f.repo.find(posted.id))!;
      expect(stored.version, posted.version);
      expect(stored.plan.allocations, posted.plan.allocations);
      expect(stored.plan.postings, posted.plan.postings);
      expect((await f.repo.outbox.pending()).single.version, posted.version);
      expect(await f.repo.checkIntegrity(), isEmpty);
    },
  );

  test('competing file connections cannot overwrite one version or exceed a refund cap', () async {
    final directory = await Directory.systemTemp.createTemp(
      'accounting-concurrency-',
    );
    addTearDown(() => directory.delete(recursive: true));
    final file = File.fromUri(directory.uri.resolve('test.sqlite'));
    final db1 = LedgerDatabase.open(file);
    addTearDown(db1.close);
    final f = await LedgerFixture.create(db1);
    final initial = await f.post(f.expense(100));
    final db2 = LedgerDatabase.open(file);
    addTearDown(db2.close);
    final second = DriftLedgerRepository(db2);
    expect(
      await second.outbox.localDeviceId(),
      await f.repo.outbox.localDeviceId(),
    );

    Future<Object> attempt(Future<LedgerTransaction> Function() action) async {
      try {
        return await action();
      } on LedgerException catch (error) {
        return error.code;
      }
    }

    Future<Object> replace(DriftLedgerRepository repo, int minor) => attempt(
      () => repo.replace(
        id: initial.id,
        expectedVersion: initial.version,
        draft: f.expense(minor),
        occurredAt: LedgerFixture.at,
      ),
    );
    final edits = await Future.wait([replace(f.repo, 80), replace(second, 90)]);
    expect(edits.whereType<LedgerTransaction>(), hasLength(1));
    expect(edits.whereType<LedgerError>(), [LedgerError.staleVersion]);

    Future<Object> refund(DriftLedgerRepository repo) => attempt(
      () => repo.post(
        bookId: f.book.id,
        draft: Refund(initial.id, [LedgerFixture.split(f.food, 60)]),
        occurredAt: LedgerFixture.at,
      ),
    );
    final refunds = await Future.wait([refund(f.repo), refund(second)]);
    expect(refunds.whereType<LedgerTransaction>(), hasLength(1));
    expect(refunds.whereType<LedgerError>(), [LedgerError.refundLimit]);
    expect(await second.outbox.pending(), hasLength(3));
    expect(await f.repo.checkIntegrity(), isEmpty);
  });

  test(
    'foreign keys reject an account from a different book even through SQL',
    () async {
      final db = LedgerDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final f = await LedgerFixture.create(db);
      final posted = await f.post(f.expense(8));
      final foreignBook = await f.repo.createBook(
        'Synthetic another ledger',
        f.book.currency,
      );
      final account = await f.repo.createAccount(
        bookId: foreignBook.id,
        name: 'Synthetic another wallet',
        currency: f.book.currency,
        kind: AccountKind.asset,
      );
      await expectLater(
        db.customStatement(
          '''
      UPDATE transaction_entries SET account_id = ? WHERE transaction_id = ? AND ordinal = 0
      ''',
          [account.id, posted.id],
        ),
        throwsA(anything),
      );
      expect(
        (await f.repo.find(posted.id))!.plan.postings.first.accountId,
        f.cash.id,
      );
      expect(await f.repo.checkIntegrity(), isEmpty);
    },
  );
}
