import 'package:accounting/design_system/motion_section.dart';
import 'package:accounting/app/theme/app_theme.dart';
import 'package:accounting/core/database/ledger_database.dart';
import 'package:accounting/core/money/money.dart';
import 'package:accounting/features/ledger/data/drift_ledger_repository.dart';
import 'package:accounting/features/ledger/domain/insight_models.dart';
import 'package:accounting/features/ledger/domain/ledger.dart';
import 'package:accounting/features/ledger/domain/ledger_management.dart';
import 'package:accounting/features/ledger/presentation/budget_page.dart';
import 'package:accounting/features/ledger/presentation/report_charts.dart';
import 'package:accounting/features/security/presentation/privacy_scope.dart';
import 'package:accounting/l10n/generated/app_localizations.dart';
import 'package:drift/native.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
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

  testWidgets('budget proportional display is removed in amount privacy', (
    tester,
  ) async {
    Widget screen(bool hidden) => ProviderScope(
      child: WidgetsApp(
        color: AppTheme.seed,
        locale: const Locale('en'),
        localizationsDelegates: const [AppLocalizations.delegate],
        supportedLocales: AppLocalizations.supportedLocales,
        pageRouteBuilder: <T>(settings, builder) => PageRouteBuilder<T>(
          settings: settings,
          pageBuilder: (context, _, _) => builder(context),
        ),
        home: AppTheme(
          child: AmountPrivacy(
            hidden: hidden,
            child: Center(
              child: SizedBox(
                width: 200,
                child: BudgetProgress(
                  spent: BigInt.from(50),
                  total: BigInt.from(100),
                  overspent: false,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    final semantics = tester.ensureSemantics();
    try {
      await tester.pumpWidget(screen(false));
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('Budget usage'), findsOneWidget);
      expect(find.byType(LedgerProgress), findsOneWidget);
      await tester.pumpWidget(screen(true));
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('Budget usage'), findsNothing);
      expect(find.byType(LedgerProgress), findsNothing);
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('trend highlights the segment selected in the date control', (
    tester,
  ) async {
    final points = [
      for (var day = 1; day <= 2; day++)
        (
          range: calendarDay(DateTime(2026, 12, day)),
          flow: (
            income: BigInt.from(day * 100),
            expense: BigInt.from(day * 75),
          ),
          netAssets: BigInt.zero,
        ),
    ];
    DateRange? opened;
    await tester.pumpWidget(
      ProviderScope(
        child: WidgetsApp(
          color: AppTheme.seed,
          locale: const Locale('en'),
          localizationsDelegates: const [AppLocalizations.delegate],
          supportedLocales: AppLocalizations.supportedLocales,
          pageRouteBuilder: <T>(settings, builder) => PageRouteBuilder<T>(
            settings: settings,
            pageBuilder: (context, _, _) => builder(context),
          ),
          home: AppTheme(
            child: ReportTrend(
              currency: book.currency,
              points: points,
              onDrill: (point, _) => opened = point.range,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    LineChartData chart() =>
        tester.widget<LineChart>(find.byType(LineChart)).data;
    expect(chart().extraLinesData.verticalLines.single.x, 1);
    expect(chart().lineBarsData.last.dashArray, isNotEmpty);
    await tester.tap(find.text(insightRangeLabel(points.last.range)));
    await tester.pumpAndSettle();
    await tester.tap(find.text(insightRangeLabel(points.first.range)));
    await tester.pumpAndSettle();
    expect(chart().extraLinesData.verticalLines.single.x, 0);
    await tester.tap(find.text('View matching bills'));
    expect(opened, points.first.range);
  });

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
    final cashAsset = report.assets.singleWhere(
      (row) => row.id == fixture.cash.id,
    );
    expect(cashAsset.firstDay, DateTime(2025, 11));
    final assetHistory = await repo.searchActivity(
      ActivityFilter(
        bookId: book.id,
        accountId: cashAsset.id,
        range: (start: cashAsset.firstDay, end: month.end),
      ),
    );
    expect(
      assetHistory.last.entry.cursor.occurredAt.toLocal(),
      cashAsset.firstDay,
    );
    expect(
      assetHistory.any((hit) => hit.entry.kind == TransactionKind.opening),
      isTrue,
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

  test('partial month daily average and comparisons use matching elapsed civil days', () async {
    final selected = calendarMonth(DateTime(2028, 3));
    for (final (day, minor) in [
      (DateTime(2028, 3, 1), 300),
      (DateTime(2028, 3, 3, 23, 59), 400),
      (DateTime(2028, 3, 4), 999),
      (DateTime(2028, 2, 3), 600),
      (DateTime(2028, 2, 4), 999),
      (DateTime(2027, 3, 3), 500),
      (DateTime(2027, 3, 4), 999),
    ]) {
      await fixture.post(fixture.expense(minor), occurredAt: day);
    }
    final result = await repo.report(
      (bookId: book.id, currency: book.currency),
      selected,
      ReportGrain.day,
      asOf: DateTime(2028, 3, 3, 12),
    );
    expect(result.periods.current.end, DateTime(2028, 3, 4));
    expect(result.periods.previous.end, DateTime(2028, 2, 4));
    expect(result.periods.annual.end, DateTime(2027, 3, 4));
    expect(result.points, hasLength(3));
    expect(result.total.expense, BigInt.from(700));
    expect(result.dailyExpense, BigInt.from(233));
    expect(result.previous.expense, BigInt.from(600));
    expect(result.annual.expense, BigInt.from(500));
    expect(result.expenses.single.minor, result.total.expense);
    expect(result.largest, hasLength(2));

    final leap = reportPeriods(
      calendarMonth(DateTime(2028, 3)),
      asOf: DateTime(2028, 3, 30),
    );
    expect(leap.previous.end, DateTime(2028, 3));
  });

  test(
    'filtered flow and calendar total only selected split after refunds',
    () async {
      final date = DateTime(2026, 11, 28);
      final expense = await repo.post(
        bookId: book.id,
        draft: CashFlow.expense(LedgerFixture.amount(fixture.cash, 1000), [
          LedgerFixture.split(fixture.food, 700),
          LedgerFixture.split(fixture.travel, 300),
        ]),
        occurredAt: date,
        memo: 'QA split',
      );
      await fixture.repo.post(
        bookId: book.id,
        draft: Refund(expense.id, [LedgerFixture.split(fixture.travel, 100)]),
        occurredAt: date,
        memo: 'QA refund',
      );
      final filter = ActivityFilter(
        bookId: book.id,
        categoryId: fixture.travel.id,
        text: 'QA',
      );
      final totals = (await repo.activityTotals(filter))[book.currency]!;
      expect(totals.expense, BigInt.from(200));
      expect((await repo.activityTotalsByDay(filter, date))[date.day], totals);
      expect(
        (await repo.searchActivity(filter))
            .map((hit) => hit.categoryContribution),
        unorderedEquals([300, -100]),
      );
    },
  );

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

  test(
    'deleting a budget uses its latest revision and recalculates rollover',
    () async {
      final january = calendarMonth(DateTime(2026, 1));
      final february = calendarMonth(DateTime(2026, 2));
      for (final range in [january, february]) {
        await repo.saveBudget(
          bookId: book.id,
          categoryId: null,
          range: range,
          minor: 1000,
          monthly: true,
          rollover: true,
        );
      }
      await fixture.post(fixture.expense(200), occurredAt: january.start);
      final saved = await repo.budgets(book.id, february.start);
      expect(saved.first.carried, BigInt.from(800));
      final jan = saved.last.plan;
      await repo.saveBudget(
        bookId: book.id,
        categoryId: null,
        range: january,
        minor: 900,
        monthly: true,
        rollover: true,
        previous: jan,
      );
      await expectLater(
        repo.deleteBudget(jan),
        throwsA(
          isA<LedgerException>().having(
            (error) => error.code,
            'code',
            LedgerError.staleVersion,
          ),
        ),
      );
      await repo.deleteBudget(
        (await repo.budgets(book.id, february.start)).last.plan,
      );
      final remaining = await repo.budgets(book.id, february.start);
      expect(remaining.single.carried, BigInt.zero);
      expect((await repo.totals(book.id)).expense, BigInt.from(200));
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
