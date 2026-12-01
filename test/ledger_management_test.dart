import 'dart:convert';

import 'package:accounting/core/database/ledger_database.dart';
import 'package:accounting/core/money/money.dart';
import 'package:accounting/features/ledger/data/drift_ledger_repository.dart';
import 'package:accounting/features/ledger/domain/ledger.dart';
import 'package:accounting/features/ledger/domain/ledger_management.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/ledger_fixture.dart';

const decoration = (symbol: LedgerSymbol.food, tint: LedgerTint.blue);
String get _term => '合成账单 %';

EntrySelection pick(LedgerTransaction entry) =>
    (id: entry.id, version: entry.version);
Matcher errorCode(LedgerError code) =>
    isA<LedgerException>().having((error) => error.code, 'code', code);

void main() {
  late LedgerDatabase db;
  late LedgerFixture fixture;
  late DriftLedgerRepository repo;
  late String book;

  setUp(() async {
    db = LedgerDatabase(NativeDatabase.memory());
    fixture = await LedgerFixture.create(db);
    repo = fixture.repo;
    book = fixture.book.id;
  });
  tearDown(() => db.close());

  test(
    'category aliases retain historical allocations and tags are versioned',
    () async {
      final child = await repo.saveCategory(
        bookId: book,
        name: 'Synthetic subcategory',
        kind: CategoryKind.expense,
        parentId: fixture.food.id,
        position: 3,
        hidden: false,
        archived: false,
        decoration: decoration,
      );
      await expectLater(
        repo.saveCategory(
          bookId: book,
          name: 'Too deep',
          kind: CategoryKind.expense,
          parentId: child.category.id,
          position: 0,
          hidden: false,
          archived: false,
          decoration: decoration,
        ),
        throwsA(errorCode(LedgerError.invalidManagement)),
      );

      final expense = await fixture.post(
        CashFlow.expense(LedgerFixture.amount(fixture.cash, 900), [
          LedgerFixture.split(child.category, 900),
        ]),
      );
      final refund = await fixture.post(
        Refund(expense.id, [LedgerFixture.split(child.category, 300)]),
      );
      final groceries = await repo.saveTag(book, 'Synthetic food tag');
      final other = await repo.saveTag(book, 'Synthetic %');
      final tagged = await repo.setEntryTags(pick(expense), {
        groceries.id,
        other.id,
      });
      expect(tagged.version, isNot(expense.version));
      final snapshot = jsonDecode(
        (await repo.outbox.pending()).last.payload,
      ) as Map<String, dynamic>;
      expect(
        (snapshot['tags'] as List).map((value) => value['id']),
        unorderedEquals([groceries.id, other.id]),
      );
      await repo.saveTag(book, other.name, id: other.id, archived: true);
      expect(
        (await repo.tagsForEntry(expense.id))
            .where((item) => item.archived)
            .single
            .id,
        other.id,
      );

      expect(
        (await repo.searchActivity(
          ActivityFilter(bookId: book, categoryId: fixture.food.id),
        )).length,
        2,
      );
      await repo.mergeCategories(book, child.category.id, fixture.travel.id);
      final canonical = await repo.searchActivity(
        ActivityFilter(bookId: book, categoryId: fixture.travel.id),
      );
      expect(
        canonical.map((hit) => hit.entry.cursor.id),
        unorderedEquals([expense.id, refund.id]),
      );
      expect(canonical.map((hit) => hit.entry.categoryId).toSet(), {
        fixture.travel.id,
      });
      for (final name in [child.category.name, fixture.travel.name]) {
        final byName = await repo.searchActivity(ActivityFilter(text: name));
        expect(
          byName.map((hit) => hit.entry.cursor.id),
          unorderedEquals([expense.id, refund.id]),
        );
      }
      final byArchivedTag = await repo.searchActivity(
        ActivityFilter(text: other.name.toUpperCase()),
      );
      expect(byArchivedTag.single.entry.cursor.id, expense.id);
      expect(
        (await repo.searchActivity(
          ActivityFilter(bookId: book, categoryId: fixture.food.id),
        )),
        isEmpty,
      );
      expect(
        (await repo.searchActivity(ActivityFilter(text: '%', tagId: other.id)))
            .single
            .entry
            .cursor
            .id,
        expense.id,
      );
      expect(
        (await repo.find(expense.id))!.plan.allocations.single.categoryId,
        child.category.id,
      );
      expect(await repo.refundCapacity(expense.id), {child.category.id: 600});
      expect((await repo.totals(book)).expense, BigInt.from(600));
      expect(await repo.checkIntegrity(), isEmpty);
    },
  );

  test('search filters exact amounts, either transfer leg, and stable equal-value cursors', () async {
    final local = DateTime(2026, 11, 15);
    final anotherDay = DateTime(2026, 11, 16);
    Future<LedgerTransaction> bill(int minor, DateTime date, [String? memo]) =>
        repo.post(
          bookId: book,
          draft: fixture.expense(minor),
          occurredAt: date,
          memo: memo,
        );
    final first = await bill(500, local, _term);
    final second = await bill(500, local, _term);
    final third = await bill(300, local);
    await bill(990, anotherDay, 'Other day');
    final transfer = await fixture.post(
      Transfer(
        from: LedgerFixture.amount(fixture.cash, 125),
        to: LedgerFixture.amount(fixture.card, 125),
      ),
      occurredAt: local,
    );
    final filter = ActivityFilter(
      bookId: book,
      range: calendarDay(local),
      kind: TransactionKind.expense,
      minimum: 300,
      maximum: 500,
      order: EntryOrder.highest,
    );
    final page = await repo.searchActivity(filter, limit: 1);
    final cursor = page.single.entry.cursor;
    final rest = await repo.searchActivity(
      filter,
      after: (
        id: cursor.id,
        occurredAt: cursor.occurredAt,
        worth: page.single.worth,
      ),
    );
    expect(
      [...page, ...rest].map((hit) => hit.entry.cursor.id),
      unorderedEquals([first.id, second.id, third.id]),
    );
    expect(rest.last.entry.cursor.id, third.id);
    final matches = await repo.searchActivity(
      ActivityFilter(bookId: book, accountId: fixture.card.id),
    );
    expect(matches.single.entry.cursor.id, transfer.id);
    final lexical = await repo.searchActivity(ActivityFilter(text: _term));
    expect(
      lexical.map((hit) => hit.entry.cursor.id),
      unorderedEquals([first.id, second.id]),
    );
    final totals = await repo.totalsByDay(book, local);
    expect(totals[15]!.expense, BigInt.from(1300));
    expect(totals[16]!.expense, BigInt.from(990));
  });

  test('opening, calibration, loan principal, repayment and portfolio stay consistent', () async {
    Future<WalletProfile> wallet(String name, WalletType type, int minor) =>
        repo.saveWallet(
          bookId: book,
          currency: fixture.book.currency,
          occurredAt: LedgerFixture.at,
          opening: Money(fixture.book.currency, minor),
          settings: WalletSettings(
            name: name,
            type: type,
            limitMinor: type.revolving ? 50000 : null,
            statementDay: type.revolving ? 18 : null,
            paymentDay: type.revolving ? 31 : null,
            reminder: type.revolving,
          ),
        );
    final bank = await wallet('Synthetic bank', WalletType.bank, 1000);
    final credit = await wallet('Synthetic credit', WalletType.creditCard, 500);
    final borrowed = await wallet('Synthetic debt', WalletType.borrowed, 0);
    final lent = await wallet('Synthetic receivable', WalletType.lent, 0);
    await fixture.post(
      Transfer(
        from: LedgerFixture.amount(borrowed.account, 250),
        to: LedgerFixture.amount(bank.account, 250),
      ),
    );
    await fixture.post(
      Transfer(
        from: LedgerFixture.amount(bank.account, 100),
        to: LedgerFixture.amount(lent.account, 100),
      ),
    );
    await fixture.post(
      Transfer(
        from: LedgerFixture.amount(bank.account, 200),
        to: LedgerFixture.amount(credit.account, 200),
      ),
    );
    expect((await repo.balance(credit.account.id)).minor, BigInt.from(300));
    expect((await repo.balance(borrowed.account.id)).minor, BigInt.from(250));
    expect((await repo.balance(lent.account.id)).minor, BigInt.from(100));
    expect(credit.limitMinor, 50000);
    expect(credit.reminder, isTrue);
    expect(
      nextMonthlyPayment(DateTime(2027, 2, 15), 31),
      DateTime(2027, 2, 28),
    );
    final target = Money(fixture.book.currency, 800);
    expect(
      (await repo.calibrateWallet(
        id: bank.account.id,
        target: target,
        occurredAt: LedgerFixture.at,
      ))!.plan.kind,
      TransactionKind.adjustment,
    );
    expect(
      await repo.calibrateWallet(
        id: bank.account.id,
        target: target,
        occurredAt: LedgerFixture.at,
      ),
      isNull,
    );
    final position = (await repo.portfolio(book)).valued!;
    expect(position.assets, BigInt.from(900));
    expect(position.liabilities, BigInt.from(550));
    expect(await repo.totals(book), (
      income: BigInt.zero,
      expense: BigInt.zero,
    ));
  });

  test('cross-book moves preserve trace and tags and roll back incompatible batches', () async {
    final target = await repo.saveBook(
      name: 'Synthetic travel ledger',
      currency: fixture.book.currency,
      purpose: BookPurpose.travel,
      decoration: decoration,
    );
    final foreign = await repo.saveBook(
      name: 'Synthetic US ledger',
      currency: Currency('USD', 2),
      purpose: BookPurpose.family,
      decoration: decoration,
    );
    await repo.activateBook(target.id);
    final catalog = await repo.openCatalog((
      name: 'unused',
      currency: fixture.book.currency,
      accounts: [],
      categories: [],
    ));
    expect(catalog.book.id, target.id);
    final wallet = await repo.createAccount(
      bookId: target.id,
      name: fixture.cash.name,
      currency: fixture.book.currency,
      kind: AccountKind.asset,
    );

    final tag = await repo.saveTag(book, 'Synthetic travel tag');
    final original = await fixture.post(fixture.expense(775));
    final tagged = await repo.setEntryTags(pick(original), {tag.id});
    final incompatible = await fixture.post(
      fixture.expense(300, account: fixture.card),
    );
    await expectLater(
      repo.moveEntries([pick(tagged), pick(incompatible)], target.id),
      throwsA(errorCode(LedgerError.incompatibleMove)),
    );
    expect(await repo.list(target.id), isEmpty);
    expect(await repo.tags(target.id), isEmpty);
    expect((await repo.find(tagged.id))!.deletedAt, isNull);
    await expectLater(
      repo.moveEntries([pick(tagged)], foreign.id),
      throwsA(errorCode(LedgerError.incompatibleMove)),
    );
    await repo.moveEntries([pick(tagged)], target.id);
    final moved = (await repo.list(target.id)).single;
    final movedEntry = (await repo.find(moved.cursor.id))!;
    expect(movedEntry.source, (type: 'book-move', key: original.id));
    expect((await repo.tagsForEntry(movedEntry.id)).single.name, tag.name);
    expect((await repo.balance(wallet.id)).minor, -BigInt.from(775));
    final tombstone = (await repo.find(original.id))!;
    expect(tombstone.deletedAt, isNotNull);
    await expectLater(
      repo.restore(tombstone.id, expectedVersion: tombstone.version),
      throwsA(errorCode(LedgerError.linkedTransaction)),
    );
    final combined = await repo.totalsAcrossBooks(
      calendarMonth(LedgerFixture.at.toLocal()),
    );
    expect(combined[fixture.book.currency]!.expense, BigInt.from(1075));
    expect(combined[foreign.currency]!.expense, BigInt.zero);
    expect(await repo.checkIntegrity(), isEmpty);
  });

  test(
    'deleting metadata preserves both current and prior bill references',
    () async {
      final expense = await fixture.post(fixture.expense(500));
      final tag = await repo.saveTag(book, 'Historical tag');
      final unused = await repo.saveTag(book, 'Unused tag');
      final tagged = await repo.setEntryTags(pick(expense), {tag.id});
      final removed = await repo.setEntryTags(pick(tagged), {});
      await repo.batchEdit([pick(removed)], categoryId: fixture.travel.id);
      await repo.removeCategory(book, fixture.food.id);
      await repo.removeTag(book, tag.id);
      await repo.removeTag(book, unused.id);
      expect(
        (await repo.categoryProfiles(book))
            .singleWhere((item) => item.category.id == fixture.food.id)
            .archived,
        isTrue,
      );
      expect((await repo.tags(book)).single, (
        id: tag.id,
        bookId: book,
        name: tag.name,
        archived: true,
      ));
      expect(
        (await repo.find(expense.id))!.plan.allocations.single.categoryId,
        fixture.travel.id,
      );
      expect(await repo.checkIntegrity(), isEmpty);
    },
  );

  test('asset valuation uses manual rates and falls back to original currency totals', () async {
    final usd = Currency('USD', 2);
    final wallet = await repo.saveWallet(
      bookId: book,
      currency: usd,
      occurredAt: LedgerFixture.at,
      opening: Money(usd, 10025),
      settings: WalletSettings(
        name: 'Synthetic USD',
        type: WalletType.bank,
        valuationRate: ExchangeRate.parse('7.2'),
      ),
    );
    final valued = (await repo.portfolio(book)).valued!;
    expect(valued.assets, BigInt.from(72180));
    expect(valued.currency, fixture.book.currency);
    await repo.saveWallet(
      bookId: book,
      id: wallet.account.id,
      currency: usd,
      occurredAt: LedgerFixture.at,
      settings: WalletSettings(
        name: wallet.account.name,
        type: WalletType.bank,
        archived: true,
      ),
    );
    final fallback = await repo.portfolio(book);
    expect(fallback.valued, isNull);
    expect(
      fallback.native.singleWhere((item) => item.currency == usd).assets,
      BigInt.from(10025),
    );
    final opening = (await repo.list(book)).single;
    final stored = await repo.find(opening.cursor.id);
    expect(stored!.plan.postings.first.rate, ExchangeRate.parse('7.2'));
  });

  test('batch edits and deletes are atomic with stale and refund-linked selections', () async {
    final first = await fixture.post(fixture.expense(300));
    final second = await fixture.post(fixture.expense(400));
    await repo.batchEdit(
      [pick(first), pick(second)],
      categoryId: fixture.travel.id,
      accountId: fixture.card.id,
    );
    final next = (await repo.find(first.id))!;
    final nextSecond = (await repo.find(second.id))!;
    expect((await repo.balance(fixture.cash.id)).minor, BigInt.zero);
    expect((await repo.balance(fixture.card.id)).minor, BigInt.from(700));
    expect(next.plan.allocations.single.categoryId, fixture.travel.id);
    await expectLater(
      repo.batchRemove([pick(next), pick(second)]),
      throwsA(errorCode(LedgerError.staleVersion)),
    );
    expect((await repo.find(first.id))!.deletedAt, isNull);
    final refund = await fixture.post(
      Refund(first.id, [(categoryId: fixture.travel.id, minor: 125)]),
    );
    await expectLater(
      repo.batchRemove([pick(nextSecond), pick(next)]),
      throwsA(errorCode(LedgerError.activeRefunds)),
    );
    expect((await repo.find(second.id))!.deletedAt, isNull);
    await repo.batchRemove([pick(nextSecond), pick(next), pick(refund)]);
    expect(await repo.list(book), isEmpty);
    expect((await repo.list(book, deleted: true)), hasLength(3));
    expect((await repo.balance(fixture.card.id)).minor, BigInt.zero);
  });
}
