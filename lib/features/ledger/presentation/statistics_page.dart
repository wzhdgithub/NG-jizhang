import 'package:accounting/app/router/ledger_shared_surface.dart';
import 'package:accounting/features/ledger/presentation/ledger_details_route.dart';
import 'package:accounting/features/ledger/presentation/entry_context_menu.dart';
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
import 'package:accounting/design_system/motion_section.dart';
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
  bool _compare = false;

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
      collapsible: true,
      heading: PageHeading(title: strings.statistics),
      children: [
        if (scope != null) ...[
          Row(
            children: [
              Expanded(
                child: LedgerOption(
                  title: insightRangeLabel(_range),
                  fitTitle: true,
                  subtitle: scope.bookId == null
                      ? '${strings.allBooks} · ${scope.currency.code}'
                      : '${selected?.book.name ?? book!.name} · ${scope.currency.code}',
                  glyph: LedgerGlyphs.calendar,
                  compact: true,
                  onPressed: _pickPeriod,
                ),
              ),
              const SizedBox(width: LedgerSpace.xs),
              LedgerIconButton(
                glyph: LedgerGlyphs.book,
                label: strings.reportScope,
                onPressed: books.isEmpty
                    ? null
                    : () => _pickScope(books, scope),
              ),
            ],
          ),
          const LedgerRule(),
          const SizedBox(height: LedgerSpace.sm),
          _ReportBody(
            scope: scope,
            range: _range,
            grain: reportGrainFor(_range, _grain),
            showComparison: _compare,
            onCompare: () => setState(() => _compare = !_compare),
            onGrain: _pickGrain,
          ),
        ] else
          LedgerResult(
            value: catalog,
            retry: () => ref.invalidate(catalogRequest),
            builder: (_) => const SizedBox.shrink(),
          ),
      ],
    );
  }

  Future<void> _pickScope(List<BookProfile> books, ReportScope scope) async {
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
      isSelected: (item) => item == scope,
    );
    if (mounted && result != null) setState(() => _chosen = result);
  }

  Future<void> _pickGrain() async {
    final strings = context.strings;
    final selected = await selectLedgerOption(
      context,
      strings.reportGrain,
      ReportGrain.values
          .where((item) => reportGrainFor(_range, item) == item)
          .map((item) => (item, _grainLabel(strings, item))),
      isSelected: (item) => item == reportGrainFor(_range, _grain),
    );
    if (mounted && selected != null) setState(() => _grain = selected);
  }

  Future<void> _pickPeriod() async {
    final selected = await choosePeriod(
      context,
      _range,
      allowAll: false,
      allowReports: true,
    );
    if (!mounted || selected?.range == null) return;
    final range = selected!.range!;
    setState(() {
      _range = range;
      _grain = civilDays(range.start, range.end) > 90
          ? ReportGrain.month
          : ReportGrain.day;
    });
  }
}

String _grainLabel(AppLocalizations strings, ReportGrain grain) =>
    switch (grain) {
      ReportGrain.day => strings.reportDaily,
      ReportGrain.week => strings.reportWeekly,
      ReportGrain.month => strings.reportMonthly,
      ReportGrain.year => strings.reportYearly,
    };

class _ReportBody extends ConsumerStatefulWidget {
  const _ReportBody({
    required this.scope,
    required this.range,
    required this.grain,
    required this.showComparison,
    required this.onCompare,
    required this.onGrain,
  });
  final ReportScope scope;
  final DateRange range;
  final ReportGrain grain;
  final bool showComparison;
  final VoidCallback onCompare;
  final VoidCallback onGrain;

  @override
  ConsumerState<_ReportBody> createState() => _ReportBodyState();
}

class _ReportBodyState extends ConsumerState<_ReportBody> {
  ({ReportRequest request, LedgerReport data})? _displayed;

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final scope = widget.scope;
    final grain = widget.grain;
    final parameters = (scope: scope, range: widget.range, grain: grain);
    final request = ledgerReportProvider(parameters);
    final result = ref.watch(request);
    if (_displayed?.request.scope != scope || result.hasError) {
      _displayed = null;
    }
    if (result case AsyncData(:final value)) {
      _displayed = (request: parameters, data: value);
    }
    final previous = _displayed;
    final pending = result.isLoading && previous != null;
    return LedgerResult(
      key: ValueKey(scope),
      value: pending ? AsyncData(previous.data) : result,
      retainOnRefresh: true,
      retry: () => ref.invalidate(request),
      builder: (report) {
        void open(
          DateRange dates, {
          String? bookId,
          String? category,
          String? account,
          CategoryKind? flow,
        }) {
          if (pending) return;
          context.push(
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
        }

        final spending = report.expenses;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Summary(report: report, scope: scope),
            const SizedBox(height: LedgerSpace.sm),
            LedgerPanel(
              child: ReportTrend(
                currency: scope.currency,
                points: report.points,
                control: LedgerButton(
                  label: _grainLabel(strings, previous?.request.grain ?? grain),
                  onPressed: widget.onGrain,
                  animateLabel: true,
                ),
                onDrill: (point, flow) => open(point.range, flow: flow),
              ),
            ),
            const SizedBox(height: LedgerSpace.sm),
            LedgerPanel(
              child: ReportShares(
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
                        report.periods.current,
                        bookId: item.bookId,
                        category: item.id,
                        flow: CategoryKind.expense,
                      ),
                    ),
                ],
              ),
            ),
            LedgerOption(
              title: strings.reportComparison,
              glyph: LedgerGlyphs.calendar,
              compact: true,
              expanded: widget.showComparison,
              onPressed: widget.onCompare,
            ),
            LedgerSection(
              child: widget.showComparison
                  ? _Comparisons(report: report)
                  : null,
            ),
            const SizedBox(height: LedgerSpace.sm),
            SectionHeading(strings.reportRank),
            if (report.largest.isEmpty)
              Text(
                strings.reportNoData,
                style: LedgerType.label(context.tones.muted),
              ),
            for (final hit in report.largest)
              LedgerOption(
                key: ValueKey(hit.entry.cursor.id),
                coveredBottom: LedgerDock.contentInset(context),
                title: hit.entry.memo?.trim().isNotEmpty == true
                    ? hit.entry.memo!.trim()
                    : strings.expense,
                subtitle:
                    "${scope.bookId == null ? '${hit.bookName} · ' : ''}${ledgerDate(hit.entry.cursor.occurredAt)}",
                glyph: LedgerGlyphs.bag,
                titleFlex: 3,
                adaptiveTrailing: Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: LedgerSharedElement(
                    LedgerSharedSlot.amount,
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
                onOpen: pending
                    ? null
                    : (origin) => openLedgerDetails(
                        context,
                        hit.entry.cursor.id,
                        origin,
                        preview: (
                          title: hit.categoryName ?? strings.expense,
                          glyph: LedgerGlyphs.bag,
                          tint: null,
                          amount: hit.entry.amount,
                          kind: hit.entry.kind,
                        ),
                      ),
                onContextMenu: pending
                    ? null
                    : (anchor, press) => showEntryContextMenu(
                        anchor,
                        hit.entry.cursor.id,
                        press,
                      ),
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
                      (start: item.firstDay, end: report.periods.current.end),
                      bookId: item.bookId,
                      account: item.id,
                    ),
                  ),
              ],
            ),
            if (scope.bookId case final id?) ...[
              const SizedBox(height: LedgerSpace.lg),
              _BudgetReport(
                bookId: id,
                currency: scope.currency,
                range: previous?.request.range ?? widget.range,
              ),
            ],
          ],
        );
      },
    );
  }
}

class _Summary extends StatelessWidget {
  const _Summary({required this.report, required this.scope});
  final LedgerReport report;
  final ReportScope scope;

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final totals = report.total;
    String value(BigInt minor) =>
        visibleLedgerMoney(context, scope.currency, minor, strings.localeName);
    return LedgerBalancePanel(
      label: strings.periodBalance,
      caption: strings.reportThrough(
        ledgerDay(civilShift(report.periods.current.end, -1)),
      ),
      value: value(totals.income - totals.expense),
      breakdown: [
        (strings.income, value(totals.income)),
        (strings.expense, value(totals.expense)),
        (strings.dailyAverage, value(report.dailyExpense)),
      ],
    );
  }
}

class _Comparisons extends StatelessWidget {
  const _Comparisons({required this.report});
  final LedgerReport report;

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final hidden = AmountPrivacy.hides(context);
    String compare(BigInt current, BigInt baseline) {
      if (hidden) return '••••';
      final difference = changeInBasisPoints(current, baseline);
      return difference == null
          ? strings.noComparison
          : formatPercent(difference);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (label, range, baseline) in [
          (strings.reportPrevious, report.periods.previous, report.previous),
          (strings.reportAnnual, report.periods.annual, report.annual),
        ]) ...[
          SectionHeading(label),
          Text(
            insightRangeLabel(range),
            style: LedgerType.label(context.tones.muted),
          ),
          DetailValue(
            strings.income,
            compare(report.total.income, baseline.income),
          ),
          DetailValue(
            strings.expense,
            compare(report.total.expense, baseline.expense),
          ),
          DetailValue(
            strings.periodBalance,
            compare(
              report.total.income - report.total.expense,
              baseline.income - baseline.expense,
            ),
          ),
        ],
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
                    monetary: true,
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
