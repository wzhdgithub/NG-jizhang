import 'package:accounting/core/database/ledger_database.dart';
import 'package:accounting/core/money/money.dart';
import 'package:accounting/features/ledger/data/drift_ledger_repository.dart';
import 'package:accounting/features/ledger/domain/insight_models.dart';
import 'package:accounting/features/ledger/domain/ledger.dart';
import 'package:accounting/features/ledger/domain/ledger_management.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/ledger_fixture.dart';

void main() {
  late LedgerDatabase db;
  late LedgerFixture fixture;
  late DriftLedgerRepository repo;
  late Book book;

  setUp(() async {
    db = LedgerDatabase(NativeDatabase.memory());
    fixture = await LedgerFixture.create(db);
    repo = fixture.repo;
    book = fixture.book;
  });
  tearDown(() => db.close());

  test('report summaries reconcile refunds, ranking, drilldown and book-minor assets', () async {
    final month = calendarMonth(DateTime(2026, 11));
    await fixture.post(
      BalanceEntry.opening(LedgerFixture.amount(fixture.cash, 10000)),
      occurredAt: DateTime(2026, 10, 1),
    );
    await fixture.post(
      fixture.expense(500),
      occurredAt: DateTime(2026, 10, 11),
    );
    await fixture.post(fixture.expense(200), occurredAt: DateTime(2025, 11, 1));
    final expense = await fixture.post(
      fixture.expense(1200),
      occurredAt: DateTime(2026, 11, 2),
    );
    final refund = await fixture.post(
      Refund(expense.id, [LedgerFixture.split(fixture.food, 200)]),
      occurredAt: DateTime(2026, 11, 3),
    );
    await fixture.post(
      CashFlow.income(LedgerFixture.amount(fixture.cash, 3000), [
        LedgerFixture.split(fixture.salary, 3000),
      ]),
      occurredAt: DateTime(2026, 11, 5),
    );
    await fixture.post(
      Transfer(
        from: LedgerFixture.amount(fixture.cash, 100),
        to: LedgerFixture.amount(fixture.card, 100),
      ),
      occurredAt: DateTime(2026, 11, 6),
    );
    await fixture.post(fixture.expense(499), occurredAt: month.end);

    final report = await repo.report(
      (bookId: book.id, currency: book.currency),
      month,
      ReportGrain.day,
    );
    expect(
      report.total,
      await repo.totals(book.id, start: month.start, end: month.end),
    );
    expect(report.total, (
      income: BigInt.from(3000),
      expense: BigInt.from(1000),
    ));
    expect(report.previous.expense, BigInt.from(500));
    expect(report.annual.expense, BigInt.from(200));
    expect(report.points.length, 30);
    expect(report.points[2].flow.expense, -BigInt.from(200));
    expect(report.points.last.netAssets, BigInt.from(11300));
    expect(
      report.assets.fold(BigInt.zero, (sum, row) => sum + row.minor),
      BigInt.from(11300),
    );
    expect(report.expenses.single.minor, BigInt.from(1000));
    expect(report.largest.single.entry.cursor.id, expense.id);
    final drill = await repo.searchActivity(
      ActivityFilter(
        bookId: book.id,
        range: month,
        flow: CategoryKind.expense,
        categoryId: report.expenses.single.id,
        includeCategoryChildren: false,
      ),
    );
    expect(drill.map((item) => item.entry.cursor.id), [refund.id, expense.id]);
  });

  test(
    'daily totals include transactions that fall outside the requested page',
    () async {
      final date = DateTime(2026, 11, 22);
      for (var index = 0; index < 32; index++) {
        await fixture.post(
          fixture.expense(10),
          occurredAt: date.add(Duration(minutes: index)),
        );
      }
      await fixture.post(
        CashFlow.income(LedgerFixture.amount(fixture.cash, 400), [
          LedgerFixture.split(fixture.salary, 400),
        ]),
        occurredAt: date,
      );
      final first = await repo.activityPage(book.id, pageSize: 30);
      expect(first.entries, hasLength(31));
      expect(first.totals[date], (
        income: BigInt.from(400),
        expense: BigInt.from(320),
      ));
      final second = await repo.activityPage(
        book.id,
        pageSize: 30,
        before: first.entries[29].cursor,
      );
      expect(second.entries, hasLength(3));
      expect(second.totals, first.totals);
    },
  );

  test(
    'cross-book reports group by book currency and retain historical FX rates',
    () async {
      final january = calendarMonth(DateTime(2026, 1));
      final usd = Currency('USD', 2);
      final extra = await repo.createBook('QA second CNY', book.currency);
      final foreign = await repo.createBook('QA USD', usd);
      final wallet = await repo.saveWallet(
        bookId: extra.id,
        currency: usd,
        occurredAt: january.start,
        opening: Money(usd, 10000),
        settings: WalletSettings(
          name: 'QA USD asset',
          type: WalletType.bank,
          valuationRate: ExchangeRate.parse('7'),
        ),
      );
      final separate = await repo.createAccount(
        bookId: foreign.id,
        name: 'QA other USD',
        currency: usd,
        kind: AccountKind.asset,
      );
      await repo.post(
        bookId: foreign.id,
        occurredAt: january.start,
        draft: BalanceEntry.opening(
          AccountAmount(separate.id, Money(usd, 5000)),
        ),
      );
      await repo.saveWallet(
        bookId: extra.id,
        id: wallet.account.id,
        currency: usd,
        occurredAt: january.start,
        settings: WalletSettings(
          name: wallet.account.name,
          type: WalletType.bank,
          valuationRate: ExchangeRate.parse('8'),
        ),
      );

      final cny = await repo.report(
        (bookId: null, currency: book.currency),
        january,
        ReportGrain.month,
      );
      final dollars = await repo.report(
        (bookId: null, currency: usd),
        january,
        ReportGrain.week,
      );
      expect(cny.points.single.netAssets, BigInt.from(70000));
      expect(dollars.points.last.netAssets, BigInt.from(5000));
      expect(
        (await repo.portfolio(extra.id)).valued!.assets,
        BigInt.from(80000),
      );
    },
  );

  test('budget history and carry recalculate atomically from linked expenses and refunds', () async {
    final january = calendarMonth(DateTime(2026, 1));
    final february = calendarMonth(DateTime(2026, 2));
    final today = DateTime(2026, 2, 10);
    Future<void> save(
      DateRange range,
      int minor, {
      bool carry = false,
      String? category,
      bool monthly = true,
      BudgetPlan? prior,
    }) => repo.saveBudget(
      bookId: book.id,
      categoryId: category,
      range: range,
      minor: minor,
      monthly: monthly,
      rollover: carry,
      previous: prior,
    );
    await save(january, 2000);
    await save(february, 2500, carry: true);
    await save(february, 2900, category: fixture.food.id);
    final original = await fixture.post(
      fixture.expense(800),
      occurredAt: january.start,
    );
    final refund = await fixture.post(
      Refund(original.id, [LedgerFixture.split(fixture.food, 200)]),
      occurredAt: DateTime(2026, 1, 20),
    );
    await fixture.post(fixture.expense(3000), occurredAt: february.start);

    List<BudgetStatus> current = await repo.budgets(book.id, today);
    final initial = current.singleWhere(
      (row) => row.plan.range == february && row.plan.categoryId == null,
    );
    final category = current.singleWhere((row) => row.plan.categoryId != null);
    expect(initial.carried, BigInt.from(1400));
    expect(initial.remaining, BigInt.from(900));
    expect(initial.daysLeft, 19);
    expect(initial.daily, BigInt.from(47));
    expect(category.remaining, -BigInt.from(100));
    await repo.delete(refund.id, expectedVersion: refund.version);
    current = await repo.budgets(book.id, today);
    expect(
      current.singleWhere((row) => row.plan.id == initial.plan.id).remaining,
      BigInt.from(700),
    );
    await save(february, 3500, carry: true, prior: initial.plan);
    await expectLater(
      save(february, 4200, carry: true, prior: initial.plan),
      throwsA(isA<LedgerException>()),
    );
    await expectLater(
      save(february, 2500),
      throwsA(
        isA<LedgerException>().having(
          (error) => error.code,
          'code',
          LedgerError.overlappingBudget,
        ),
      ),
    );
    expect(await repo.checkIntegrity(), isEmpty);
  });

  test('custom budget includes parent allocations and dates on the exclusive boundary', () async {
    final child = await repo.saveCategory(
      bookId: book.id,
      name: 'QA child',
      kind: CategoryKind.expense,
      parentId: fixture.food.id,
      position: 0,
      hidden: false,
      archived: false,
      decoration: (symbol: LedgerSymbol.food, tint: LedgerTint.green),
    );
    final interval = (start: DateTime(2026, 1, 31), end: DateTime(2026, 2, 3));
    await repo.saveBudget(
      bookId: book.id,
      categoryId: fixture.food.id,
      range: interval,
      minor: 1200,
      monthly: false,
      rollover: false,
    );
    Future<void> spend(DateTime date) => fixture.post(
      CashFlow.expense(LedgerFixture.amount(fixture.cash, 300), [
        LedgerFixture.split(child.category, 300),
      ]),
      occurredAt: date,
    );
    await spend(interval.start);
    await spend(interval.end);
    final saved = (await repo.budgets(book.id, DateTime(2026, 2, 2))).single;
    expect(saved.spent, BigInt.from(300));
    expect(saved.daysLeft, 1);
    expect(saved.daily, BigInt.from(900));
    expect(
      previousReport(calendarMonth(DateTime(2024, 3))),
      calendarMonth(DateTime(2024, 2)),
    );
    expect(
      annualComparison(calendarDay(DateTime(2024, 2, 29))),
      calendarDay(DateTime(2023, 2, 28)),
    );
    expect(
      changeInBasisPoints(BigInt.from(15), BigInt.from(12)),
      BigInt.from(2500),
    );
    expect(
      annualComparison(calendarMonth(DateTime(2025, 2))),
      calendarMonth(DateTime(2024, 2)),
    );
    expect(changeInBasisPoints(BigInt.one, BigInt.zero), isNull);
  });
}
