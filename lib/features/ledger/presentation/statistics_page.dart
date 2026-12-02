import 'package:accounting/core/money/money.dart';
import 'package:accounting/design_system/components.dart';
import 'package:accounting/design_system/glass/ledger_dock.dart';
import 'package:accounting/design_system/ledger_dialog.dart';
import 'package:accounting/design_system/ledger_glyphs.dart';
import 'package:accounting/design_system/tokens.dart';
import 'package:accounting/features/ledger/application/insight_view_models.dart';
import 'package:accounting/features/ledger/application/ledger_view_models.dart';
import 'package:accounting/features/ledger/application/management_view_models.dart';
import 'package:accounting/features/ledger/data/drift_ledger_repository.dart';
import 'package:accounting/features/ledger/domain/insight_models.dart';
import 'package:accounting/features/ledger/domain/ledger.dart';
import 'package:accounting/features/ledger/domain/ledger_management.dart';
import 'package:accounting/features/ledger/presentation/activity_filters.dart';
import 'package:accounting/features/ledger/presentation/budget_page.dart';
import 'package:accounting/features/ledger/presentation/ledger_date_picker.dart';
import 'package:accounting/features/ledger/presentation/ledger_format.dart';
import 'package:accounting/features/ledger/presentation/ledger_pages.dart';
import 'package:accounting/features/ledger/presentation/report_charts.dart';
import 'package:accounting/features/security/presentation/privacy_scope.dart';
import 'package:accounting/l10n/generated/app_localizations.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

class StatisticsPage extends ConsumerStatefulWidget {
  const StatisticsPage({super.key});

  @override
  ConsumerState<StatisticsPage> createState() => _StatisticsState();
}

class _StatisticsState extends ConsumerState<StatisticsPage> {
  DateRange _range = calendarMonth(DateTime.now());
  ReportGrain _grain = ReportGrain.day;
  ReportScope? _chosen;

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final catalogRequest = ledgerCatalogProvider(strings.localeName);
    final catalog = ref.watch(catalogRequest);
    final books =
        ref.watch(bookProfilesProvider).value ?? const <BookProfile>[];
    final book = catalog.value?.book;
    final scope = book == null
        ? null
        : _chosen ?? (bookId: book.id, currency: book.currency);
    final selected = books
        .where((profile) => profile.book.id == scope?.bookId)
        .firstOrNull;
    return LedgerScroll(
      bottomSpace: LedgerDock.contentInset(context),
      children: [
        PageHeading(
          title: strings.statistics,
          eyebrow: scope == null
              ? null
              : "${scope.bookId == null ? strings.allBooks : selected?.book.name ?? book!.name} · ${scope.currency.code}",
        ),
        if (scope != null) ...[
          Wrap(
            spacing: LedgerSpace.xs,
            runSpacing: LedgerSpace.xs,
            children: [
              LedgerButton(
                label: insightRangeLabel(_range),
                animateLabel: true,
                glyph: LedgerGlyphs.calendar,
                onPressed: () async {
                  final selected = await choosePeriod(
                    context,
                    _range,
                    allowAll: false,
                  );
                  if (mounted && selected?.range != null) {
                    setState(() => _range = selected!.range!);
                  }
                },
              ),
              LedgerButton(
                label: strings.monthlyReport,
                onPressed: () => _periodReport(yearly: false),
              ),
              LedgerButton(
                label: strings.annualReport,
                onPressed: () => _periodReport(yearly: true),
              ),
              LedgerButton(
                label: strings.reportScope,
                onPressed: books.isEmpty ? null : () => _pickScope(books),
              ),
              LedgerButton(
                label: _grainLabel(strings, _grain),
                animateLabel: true,
                onPressed: _pickGrain,
              ),
            ],
          ),
          const SizedBox(height: LedgerSpace.sm),
          _ReportBody(scope: scope, range: _range, grain: _grain),
        ] else
          LedgerResult(
            value: catalog,
            retry: () => ref.invalidate(catalogRequest),
            builder: (_) => const SizedBox.shrink(),
          ),
      ],
    );
  }

  Future<void> _pickScope(List<BookProfile> books) async {
    final strings = context.strings;
    final result = await selectLedgerOption<ReportScope>(
      context,
      strings.reportScope,
      [
        for (final profile in books)
          (
            (bookId: profile.book.id, currency: profile.book.currency),
            "${profile.book.name} · ${profile.book.currency.code}",
          ),
        for (final currency
            in books.map((profile) => profile.book.currency).toSet())
          (
            (bookId: null, currency: currency),
            "${strings.allBooks} · ${currency.code}",
          ),
      ],
    );
    if (mounted && result != null) setState(() => _chosen = result);
  }

  Future<void> _pickGrain() async {
    final strings = context.strings;
    final selected = await selectLedgerOption(
      context,
      strings.reportGrain,
      ReportGrain.values.map((item) => (item, _grainLabel(strings, item))),
    );
    if (mounted && selected != null) setState(() => _grain = selected);
  }

  Future<void> _periodReport({required bool yearly}) async {
    final selected = await pickLedgerPeriod(
      context,
      _range.start,
      yearly: yearly,
    );
    if (mounted && selected != null) {
      setState(() {
        _range = yearly
            ? (start: selected, end: DateTime(selected.year + 1))
            : calendarMonth(selected);
        _grain = yearly ? ReportGrain.month : ReportGrain.day;
      });
    }
  }
}

String _grainLabel(AppLocalizations strings, ReportGrain grain) =>
    switch (grain) {
      ReportGrain.day => strings.reportDaily,
      ReportGrain.week => strings.reportWeekly,
      ReportGrain.month => strings.reportMonthly,
      ReportGrain.year => strings.reportYearly,
    };

class _ReportBody extends ConsumerWidget {
  const _ReportBody({
    required this.scope,
    required this.range,
    required this.grain,
  });
  final ReportScope scope;
  final DateRange range;
  final ReportGrain grain;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.strings;
    final request = ledgerReportProvider((
      scope: scope,
      range: range,
      grain: grain,
    ));
    return LedgerResult(
      value: ref.watch(request),
      retainOnRefresh: true,
      retry: () => ref.invalidate(request),
      builder: (report) {
        void open(
          DateRange dates, {
          String? bookId,
          String? category,
          String? account,
          CategoryKind? flow,
        }) => context.push(
          '/activity',
          extra: ActivityFilter(
            bookId: bookId ?? scope.bookId,
            valuationCurrency: scope.currency.code,
            categoryId: category,
            accountId: account,
            range: dates,
            flow: flow,
            includeCategoryChildren: false,
          ),
        );
        final spending = report.expenses;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Summary(report: report, scope: scope, range: range),
            const SizedBox(height: LedgerSpace.md),
            ReportTrend(
              currency: scope.currency,
              points: report.points,
              onDrill: (point, flow) => open(point.range, flow: flow),
            ),
            const SizedBox(height: LedgerSpace.lg),
            ReportShares(
              title: strings.categoryBreakdown,
              chartLabel: strings.positiveShare,
              currency: scope.currency,
              slices: [
                for (final item in spending)
                  (
                    label: item.name,
                    id: (item.bookId, item.id),
                    minor: item.minor,
                    onDrill: () => open(
                      range,
                      bookId: item.bookId,
                      category: item.id,
                      flow: CategoryKind.expense,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: LedgerSpace.lg),
            SectionHeading(strings.reportRank),
            if (report.largest.isEmpty)
              Text(
                strings.reportNoData,
                style: LedgerType.label(context.tones.muted),
              ),
            for (final hit in report.largest)
              LedgerOption(
                key: ValueKey(hit.entry.cursor.id),
                iconHeroTag: 'ledger-entry-${hit.entry.cursor.id}',
                title: hit.entry.memo?.trim().isNotEmpty == true
                    ? hit.entry.memo!.trim()
                    : strings.expense,
                subtitle:
                    "${scope.bookId == null ? '${hit.bookName} · ' : ''}${ledgerDay(hit.entry.cursor.occurredAt)}",
                glyph: LedgerGlyphs.bag,
                trailing: Flexible(
                  child: Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: LedgerMotionAmount(
                      visibleLedgerMoney(
                        context,
                        scope.currency,
                        BigInt.from(hit.worth),
                        strings.localeName,
                      ),
                      style: LedgerType.amount(context.tones.ink),
                      animate: !AmountPrivacy.hides(context),
                      textAlign: TextAlign.end,
                    ),
                  ),
                ),
                onPressed: () =>
                    context.push('/details/${hit.entry.cursor.id}'),
              ),
            const SizedBox(height: LedgerSpace.lg),
            ReportTrend(
              currency: scope.currency,
              points: report.points,
              assets: true,
              onDrill: (point, _) => open(point.range),
            ),
            const SizedBox(height: LedgerSpace.lg),
            ReportShares(
              title: strings.reportAssetMix,
              chartLabel: strings.assetShare,
              currency: scope.currency,
              slices: [
                for (final item in report.assets)
                  (
                    label: item.name,
                    id: (item.bookId, item.id),
                    minor: item.minor,
                    onDrill: () => open(
                      (start: item.firstDay, end: range.end),
                      bookId: item.bookId,
                      account: item.id,
                    ),
                  ),
              ],
            ),
            if (scope.bookId case final id?) ...[
              const SizedBox(height: LedgerSpace.lg),
              _BudgetReport(bookId: id, currency: scope.currency, range: range),
            ],
          ],
        );
      },
    );
  }
}

class _Summary extends StatelessWidget {
  const _Summary({
    required this.report,
    required this.scope,
    required this.range,
  });
  final LedgerReport report;
  final ReportScope scope;
  final DateRange range;

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final colors = context.tones;
    final totals = report.total;
    final leftover = totals.income - totals.expense;
    final days = civilDays(range.start, range.end);
    String value(BigInt minor) =>
        visibleLedgerMoney(context, scope.currency, minor, strings.localeName);
    String compare(BigInt major, BigInt prior) {
      if (AmountPrivacy.hides(context)) return '••••';
      final difference = changeInBasisPoints(major, prior);
      return difference == null
          ? strings.noComparison
          : formatPercent(difference);
    }

    Widget comparisons(String title, BookTotals baseline) => Column(
      children: [
        SectionHeading(title),
        DetailValue(
          strings.income,
          compare(totals.income, baseline.income),
          animateValue: true,
        ),
        DetailValue(
          strings.expense,
          compare(totals.expense, baseline.expense),
          animateValue: true,
        ),
        DetailValue(
          strings.periodBalance,
          compare(leftover, baseline.income - baseline.expense),
          animateValue: true,
        ),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            color: colors.balance,
            borderRadius: LedgerSpace.tile,
          ),
          child: Padding(
            padding: const EdgeInsets.all(LedgerSpace.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  strings.periodBalance,
                  style: LedgerType.body(colors.balanceInk),
                ),
                const SizedBox(height: LedgerSpace.xs),
                LedgerMotionAmount(
                  value(leftover),
                  style: LedgerType.amount(colors.balanceInk, size: 34),
                  animate: !AmountPrivacy.hides(context),
                ),
              ],
            ),
          ),
        ),
        DetailValue(strings.income, value(totals.income), animateValue: true),
        DetailValue(strings.expense, value(totals.expense), animateValue: true),
        DetailValue(
          strings.dailyAverage,
          value(
            days > 0
                ? roundRatio(totals.expense, BigInt.from(days))
                : BigInt.zero,
          ),
          animateValue: true,
        ),
        comparisons(strings.reportPrevious, report.previous),
        comparisons(strings.reportAnnual, report.annual),
      ],
    );
  }
}

class _BudgetReport extends ConsumerWidget {
  const _BudgetReport({
    required this.bookId,
    required this.currency,
    required this.range,
  });
  final String bookId;
  final Currency currency;
  final DateRange range;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.strings;
    final request = budgetsProvider(bookId);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeading(strings.budgetExecution),
        LedgerResult(
          value: ref.watch(request),
          retainOnRefresh: true,
          retry: () => ref.invalidate(request),
          builder: (data) {
            final periods = data
                .where(
                  (item) =>
                      item.plan.range.start.isBefore(range.end) &&
                      item.plan.range.end.isAfter(range.start),
                )
                .toList();
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (periods.isEmpty) Text(strings.budgetEmpty),
                for (final item in periods) ...[
                  SectionHeading(item.category ?? strings.totalBudget),
                  Text(
                    insightRangeLabel(item.plan.range),
                    style: LedgerType.label(context.tones.muted),
                  ),
                  const SizedBox(height: LedgerSpace.xs),
                  BudgetProgress(
                    key: ValueKey(item.plan.id),
                    spent: item.spent,
                    total: BigInt.from(item.plan.minor) + item.carried,
                    overspent: item.remaining.isNegative,
                  ),
                  DetailValue(
                    strings.budgetRemaining,
                    visibleLedgerMoney(
                      context,
                      currency,
                      item.remaining,
                      strings.localeName,
                    ),
                    animateValue: true,
                  ),
                ],
              ],
            );
          },
        ),
      ],
    );
  }
}
