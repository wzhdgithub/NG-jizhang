import 'dart:convert';

import 'package:accounting/core/database/ledger_database.dart';
import 'package:accounting/core/money/money.dart';
import 'package:accounting/features/ledger/domain/ledger.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/ledger_fixture.dart';

Matcher failsWith(LedgerError code) =>
    throwsA(isA<LedgerException>().having((e) => e.code, 'code', code));

void main() {
  late LedgerDatabase db;
  late LedgerFixture f;

  setUp(() async {
    db = LedgerDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    f = await LedgerFixture.create(db);
  });

  test('cash flow, card repayment, loan principal and calibration use the right buckets', () async {
    final amount = LedgerFixture.amount;
    await f.post(BalanceEntry.opening(amount(f.cash, 5000)));
    await f.post(
      CashFlow.income(amount(f.cash, 20000), [
        LedgerFixture.split(f.salary, 20000),
      ]),
    );
    final expense = await f.post(f.expense(900, account: f.card));
    await f.post(Transfer(from: amount(f.cash, 600), to: amount(f.card, 600)));
    await f.post(Transfer(from: amount(f.card, 400), to: amount(f.cash, 400)));
    await f.post(BalanceEntry.adjustment(amount(f.card, -100)));

    expect(expense.plan.postings.map((row) => row.bookMinor), [-900, 900]);
    expect((await f.repo.balance(f.cash.id)).minor, BigInt.from(24800));
    expect((await f.repo.balance(f.card.id)).minor, BigInt.from(600));
    expect(await f.repo.totals(f.book.id), (
      income: BigInt.from(20000),
      expense: BigInt.from(900),
    ));
    expect(await f.repo.checkIntegrity(), isEmpty);
    await expectLater(
      f.post(BalanceEntry.opening(amount(f.cash, 1))),
      failsWith(LedgerError.duplicateOpening),
    );
  });

  test(
    'edits, deletes and restores retain IDs, snapshots and balances',
    () async {
      final start = await f.post(f.expense(100));
      final changed = await f.repo.replace(
        id: start.id,
        expectedVersion: start.version,
        draft: f.expense(175, account: f.card),
        occurredAt: LedgerFixture.at,
        memo: 'Synthetic change',
      );
      expect((await f.repo.balance(f.cash.id)).minor, BigInt.zero);
      expect((await f.repo.balance(f.card.id)).minor, BigInt.from(175));

      final deleted = await f.repo.delete(
        start.id,
        expectedVersion: changed.version,
      );
      expect(await f.repo.list(f.book.id), isEmpty);
      expect(
        (await f.repo.list(f.book.id, deleted: true)).single.cursor.id,
        start.id,
      );
      expect((await f.repo.balance(f.card.id)).minor, BigInt.zero);
      final restored = await f.repo.restore(
        start.id,
        expectedVersion: deleted.version,
      );
      expect(restored.id, start.id);
      expect(restored.deletedAt, isNull);
      expect((await f.repo.balance(f.card.id)).minor, BigInt.from(175));
      expect(await f.repo.checkIntegrity(), isEmpty);

      final operations = await f.repo.outbox.pending();
      expect(operations.map((item) => item.kind), [
        'upsert',
        'upsert',
        'delete',
        'upsert',
      ]);
      expect(operations.map((item) => item.parentVersion), [
        null,
        start.version,
        changed.version,
        deleted.version,
      ]);
      expect(operations.map((item) => item.version).toSet(), hasLength(4));
      expect(operations.map((item) => item.id).toSet(), hasLength(4));
      expect(operations.map((item) => item.deviceId).toSet(), {
        await f.repo.outbox.localDeviceId(),
      });
      final firstSnapshot =
          jsonDecode(operations.first.payload) as Map<String, dynamic>;
      expect(firstSnapshot['entries'][0]['minor'], '-100');
      expect(firstSnapshot['splits'][0]['minor'], '100');
      expect(jsonDecode(operations[2].payload)['deletedAt'], isNotNull);
      await expectLater(
        db.customStatement(
          'UPDATE sync_outbox SET payload = ? WHERE operation_id = ?',
          ['{}', operations.first.id],
        ),
        throwsA(anything),
      );
      await f.repo.outbox.markSent(operations.first.id, LedgerFixture.at);
      await f.repo.outbox.markSent(
        operations.first.id,
        LedgerFixture.at.add(const Duration(days: 1)),
      );
      expect(
        (await f.repo.outbox.pending(limit: 1)).single.id,
        operations[1].id,
      );
      final sent = await db.one(
        'SELECT sent_at FROM sync_outbox WHERE operation_id = ?',
        [operations.first.id],
      );
      expect(
        sent!.read<int>('sent_at'),
        LedgerFixture.at.millisecondsSinceEpoch,
      );
    },
  );

  test('mixed-currency transfers preserve both amounts and keep FX out of income and expense', () async {
    final usd = Currency('USD', 2);
    final foreign = await f.repo.createAccount(
      bookId: f.book.id,
      name: 'QA US cash',
      currency: usd,
      kind: AccountKind.asset,
    );
    final quote = ExchangeRate.parse('7.2');
    final transfer = await f.post(
      Transfer(
        from: LedgerFixture.amount(f.cash, 7000),
        to: LedgerFixture.amount(foreign, 1000, rate: quote),
      ),
    );
    expect(transfer.plan.postings.map((row) => row.minor), [-7000, 1000, -200]);
    expect(transfer.plan.postings.map((row) => row.bookMinor), [
      -7000,
      7200,
      -200,
    ]);
    expect(transfer.plan.postings.last.bucket, PostingBucket.exchange);
    expect((await f.repo.find(transfer.id))!.plan.postings[1].rate, quote);
    expect((await f.repo.balance(foreign.id)).minor, BigInt.from(1000));
    expect(await f.repo.totals(f.book.id), (
      income: BigInt.zero,
      expense: BigInt.zero,
    ));
    await expectLater(
      f.post(
        Transfer(
          from: LedgerFixture.amount(f.cash, 5),
          to: LedgerFixture.amount(foreign, 1),
        ),
      ),
      failsWith(LedgerError.missingRate),
    );
  });

  test(
    'split FX refunds reconcile minor units across delete and restore',
    () async {
      final jpy = Currency('JPY', 0);
      final account = await f.repo.createAccount(
        bookId: f.book.id,
        name: 'Synthetic JPY wallet',
        currency: jpy,
        kind: AccountKind.asset,
      );
      final original = await f.post(
        CashFlow.expense(
          LedgerFixture.amount(account, 3, rate: ExchangeRate.parse('0.005')),
          [LedgerFixture.split(f.food, 3)],
        ),
      );
      Refund refund(int minor) =>
          Refund(original.id, [LedgerFixture.split(f.food, minor)]);
      final first = await f.post(refund(1));
      final second = await f.post(refund(1));
      expect(first.plan.allocations.single.bookMinor, 1);
      expect(second.plan.allocations.single.bookMinor, 0);
      final edited = await f.repo.replace(
        id: first.id,
        expectedVersion: first.version,
        draft: refund(1),
        occurredAt: first.occurredAt,
        memo: 'Synthetic refund memo',
      );
      expect(edited.plan.allocations, first.plan.allocations);
      await expectLater(f.post(refund(2)), failsWith(LedgerError.refundLimit));
      await expectLater(
        f.repo.delete(original.id, expectedVersion: original.version),
        failsWith(LedgerError.activeRefunds),
      );
      final tombstone = await f.repo.delete(
        first.id,
        expectedVersion: edited.version,
      );
      final replacement = await f.post(refund(1));
      expect(replacement.plan.allocations.single.bookMinor, 1);
      final restored = await f.repo.restore(
        first.id,
        expectedVersion: tombstone.version,
      );
      expect(restored.plan.allocations.single.bookMinor, 1);
      expect((await f.repo.balance(account.id)).minor, BigInt.zero);
      expect((await f.repo.totals(f.book.id)).expense, BigInt.zero);
      expect(await f.repo.checkIntegrity(), isEmpty);
    },
  );

  test(
    'new refunds and refund date edits cannot precede the original expense',
    () async {
      final original = await f.post(f.expense(200));
      final draft = Refund(original.id, [LedgerFixture.split(f.food, 50)]);
      final earlier = original.occurredAt.subtract(
        const Duration(milliseconds: 1),
      );
      await expectLater(
        f.post(draft, occurredAt: earlier),
        failsWith(LedgerError.invalidRefund),
      );
      final refund = await f.post(draft, occurredAt: original.occurredAt);
      await expectLater(
        f.repo.replace(
          id: refund.id,
          expectedVersion: refund.version,
          draft: draft,
          occurredAt: earlier,
        ),
        failsWith(LedgerError.invalidRefund),
      );
      expect((await f.repo.find(refund.id))!.version, refund.version);
      final totals = await f.repo.totals(f.book.id);
      expect(totals.expense, BigInt.from(150));
      final deleted = await f.repo.delete(
        refund.id,
        expectedVersion: refund.version,
      );
      await f.repo.replace(
        id: original.id,
        expectedVersion: original.version,
        draft: f.expense(200),
        occurredAt: original.occurredAt.add(const Duration(days: 1)),
      );
      await expectLater(
        f.repo.restore(refund.id, expectedVersion: deleted.version),
        failsWith(LedgerError.invalidRefund),
      );
      expect((await f.repo.find(refund.id))!.deletedAt, isNotNull);
    },
  );

  test('refund caps are checked per category and restoration honors the current cap', () async {
    final expense = await f.post(
      CashFlow.expense(LedgerFixture.amount(f.cash, 100), [
        LedgerFixture.split(f.food, 30),
        LedgerFixture.split(f.travel, 70),
      ]),
    );
    expect(
      expense.plan.allocations.fold<int>(
        0,
        (total, item) => total + item.bookMinor,
      ),
      100,
    );
    await expectLater(
      f.post(Refund(expense.id, [LedgerFixture.split(f.food, 31)])),
      failsWith(LedgerError.refundLimit),
    );
    final oldRefund = await f.post(
      Refund(expense.id, [LedgerFixture.split(f.food, 30)]),
    );
    final deleted = await f.repo.delete(
      oldRefund.id,
      expectedVersion: oldRefund.version,
    );
    await f.post(
      Refund(expense.id, [
        LedgerFixture.split(f.food, 10),
        LedgerFixture.split(f.travel, 40),
      ]),
    );
    await expectLater(
      f.repo.restore(oldRefund.id, expectedVersion: deleted.version),
      failsWith(LedgerError.refundLimit),
    );
    expect((await f.repo.find(oldRefund.id))!.version, deleted.version);
    expect((await f.repo.totals(f.book.id)).expense, BigInt.from(50));
  });

  test(
    'source retries deduplicate identical writes and reject conflicting intent',
    () async {
      const source = (type: 'synthetic-import', key: 'row-1');
      final first = await f.post(f.expense(100), source: source);
      final repeated = await f.post(f.expense(100), source: source);
      expect(repeated.id, first.id);
      expect(await f.repo.outbox.pending(), hasLength(1));
      await expectLater(
        f.post(f.expense(101), source: source),
        failsWith(LedgerError.sourceConflict),
      );
      await f.repo.delete(first.id, expectedVersion: first.version);
      expect(
        (await f.post(f.expense(100), source: source)).deletedAt,
        isNotNull,
      );
      expect(await f.repo.outbox.pending(), hasLength(2));
    },
  );

  test(
    'SQLite integer limbs preserve lifetime totals above one integer',
    () async {
      const max = 9223372036854775807;
      await f.post(f.expense(max));
      await f.post(f.expense(max));
      expect(
        (await f.repo.balance(f.cash.id)).minor,
        -BigInt.from(max) * BigInt.two,
      );
      expect(
        (await f.repo.totals(f.book.id)).expense,
        BigInt.from(max) * BigInt.two,
      );
      expect(await f.repo.checkIntegrity(), isEmpty);
    },
  );

  test('invalid splits, currencies and cross-book accounts never write a transaction', () async {
    await expectLater(
      f.post(
        CashFlow.expense(LedgerFixture.amount(f.cash, 20), [
          LedgerFixture.split(f.food, 19),
        ]),
      ),
      failsWith(LedgerError.invalidSplits),
    );
    await expectLater(
      f.post(
        CashFlow.expense(LedgerFixture.amount(f.cash, 20), [
          LedgerFixture.split(f.salary, 20),
        ]),
      ),
      failsWith(LedgerError.invalidCategory),
    );
    final other = await f.repo.createBook(
      'Synthetic separate book',
      f.book.currency,
    );
    final otherAccount = await f.repo.createAccount(
      bookId: other.id,
      name: 'Other',
      currency: other.currency,
      kind: AccountKind.asset,
    );
    await expectLater(
      f.post(f.expense(2, account: otherAccount)),
      failsWith(LedgerError.wrongBook),
    );
    await expectLater(
      f.repo.createBook('Inconsistent scale', Currency('CNY', 3)),
      failsWith(LedgerError.currencyScaleMismatch),
    );
    expect(await f.repo.list(f.book.id), isEmpty);
    expect(await f.repo.outbox.pending(), isEmpty);
  });

  test(
    'date queries use a stable cursor and an exclusive end boundary',
    () async {
      final older = LedgerFixture.at.subtract(const Duration(seconds: 1));
      final first = await f.post(f.expense(1));
      final second = await f.post(f.expense(2));
      final old = await f.post(f.expense(10), occurredAt: older);
      final firstPage = await f.repo.list(f.book.id, limit: 1);
      final secondPage = await f.repo.list(
        f.book.id,
        before: firstPage.single.cursor,
      );
      expect(
        [...firstPage, ...secondPage].map((row) => row.cursor.id).toSet(),
        {old.id, first.id, second.id},
      );
      expect(secondPage.last.cursor.id, old.id);
      expect(
        (await f.repo.totals(
          f.book.id,
          start: older,
          end: LedgerFixture.at,
        )).expense,
        BigInt.from(10),
      );
    },
  );
  test('restoring a refund cannot credit a different account after an expense edit', () async {
    final original = await f.post(f.expense(100));
    final refund = await f.post(
      Refund(original.id, [LedgerFixture.split(f.food, 25)]),
    );
    final deleted = await f.repo.delete(
      refund.id,
      expectedVersion: refund.version,
    );
    await f.repo.replace(
      id: original.id,
      expectedVersion: original.version,
      draft: f.expense(100, account: f.card),
      occurredAt: LedgerFixture.at,
    );
    await expectLater(
      f.repo.restore(refund.id, expectedVersion: deleted.version),
      failsWith(LedgerError.invalidRefund),
    );
    expect((await f.repo.balance(f.cash.id)).minor, BigInt.zero);
    expect((await f.repo.balance(f.card.id)).minor, BigInt.from(100));
    expect((await f.repo.find(refund.id))!.deletedAt, isNotNull);
  });
  test('integrity checks detect a split whose amount no longer matches its entries', () async {
    final entry = await f.post(f.expense(20));
    await db.customStatement(
      'UPDATE transaction_splits SET minor = 19 WHERE transaction_id = ?',
      [entry.id],
    );
    expect(await f.repo.checkIntegrity(), ['invalid_splits']);
  });
}
