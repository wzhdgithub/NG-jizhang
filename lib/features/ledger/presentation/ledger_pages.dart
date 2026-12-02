import 'package:accounting/design_system/appearance_controls.dart';
import 'package:accounting/design_system/components.dart';
import 'package:accounting/design_system/glass/ledger_dock.dart';
import 'package:accounting/design_system/ledger_glyphs.dart';
import 'package:accounting/design_system/tokens.dart';
import 'package:accounting/features/ledger/application/ledger_view_models.dart';
import 'package:accounting/features/ledger/data/drift_ledger_repository.dart';
import 'package:accounting/features/ledger/domain/ledger.dart';
import 'package:accounting/features/ledger/domain/ledger_management.dart';
import 'package:accounting/features/ledger/presentation/dashboard_overview.dart';
import 'package:accounting/features/ledger/presentation/management_components.dart';
import 'package:accounting/features/ledger/presentation/ledger_format.dart';
import 'package:accounting/features/ledger/presentation/budget_page.dart';
import 'package:accounting/features/security/presentation/privacy_page.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter/foundation.dart' show kReleaseMode;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:prism_ui/icons/glyph.dart';
import 'package:prism_ui/icons/glyphs.dart';
import 'package:prism_ui/icons/glyph_icon.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

class LiveDashboardPage extends ConsumerWidget {
  const LiveDashboardPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.strings;
    final colors = context.tones;
    final provider = ledgerCatalogProvider(strings.localeName);
    final catalog = ref.watch(provider);
    return LedgerScroll.slivers(
      bottomSpace: LedgerDock.contentInset(context),
      slivers: [
        SliverToBoxAdapter(
          child: Row(
            children: [
              Expanded(
                child: prism.PressSurface(
                  fill: const Color(0x00000000),
                  shape: RoundedRectangleBorder(borderRadius: LedgerSpace.tile),
                  minimum: const BoxConstraints(
                    minHeight: LedgerSpace.controlHeight,
                  ),
                  onPressed: () => context.push('/books'),
                  child: Row(
                    children: [
                      GlyphIcon(
                        LedgerGlyphs.book,
                        color: colors.accent,
                        size: 23,
                      ),
                      const SizedBox(width: LedgerSpace.xs),
                      Expanded(
                        child: Text(
                          catalog.value?.book.name ?? strings.ledger,
                          style: LedgerType.section(colors.ink),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              LedgerIconButton(
                glyph: Glyphs.search,
                label: strings.search,
                onPressed: () => context.push('/activity?global=true'),
              ),
              const SizedBox(width: LedgerSpace.xxs),
              LedgerIconButton(
                glyph: LedgerGlyphs.calendar,
                label: strings.calendar,
                onPressed: () => context.push('/activity?calendar=true'),
              ),
              const QuickAmountPrivacy(),
            ],
          ),
        ),
        const SliverToBoxAdapter(child: SizedBox(height: LedgerSpace.sm)),
        LedgerResult.sliver(
          value: catalog,
          retry: () => ref.invalidate(provider),
          builder: (catalog) => SliverMainAxisGroup(
            slivers: [
              SliverToBoxAdapter(child: DashboardOverview(book: catalog.book)),
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.only(top: LedgerSpace.md),
                  child: Row(
                    children: [
                      Expanded(child: SectionHeading(strings.flow)),
                      LedgerButton(
                        label: strings.filtersLabel,
                        onPressed: () => context.push('/activity'),
                      ),
                    ],
                  ),
                ),
              ),
              _Activity(key: ValueKey(catalog.book.id), catalog: catalog),
            ],
          ),
        ),
      ],
    );
  }
}

class LiveProfilePage extends StatelessWidget {
  const LiveProfilePage({super.key});

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    return _CatalogPage(
      title: strings.profile,
      content: (context, catalog) => [
        _ProfileGroup(strings.bookAndBudget, [
          BudgetShortcut(book: catalog.book),
          _option(context, strings.manageBooks, LedgerGlyphs.book, '/books'),
          _option(
            context,
            strings.manageCategories,
            LedgerGlyphs.bag,
            '/categories',
          ),
          _option(context, strings.manageTags, LedgerGlyphs.tag, '/tags'),
          _option(context, strings.recycleBin, LedgerGlyphs.delete, '/recycle'),
        ]),
        _ProfileGroup(strings.entryTools, [
          _option(
            context,
            strings.captureTitle,
            LedgerGlyphs.phone,
            '/capture',
          ),
          _option(
            context,
            strings.recurringEntries,
            LedgerGlyphs.calendar,
            '/recurring',
          ),
          _option(
            context,
            strings.entryTemplates,
            LedgerGlyphs.book,
            '/templates',
          ),
          _option(
            context,
            strings.reimbursements,
            LedgerGlyphs.wallet,
            '/reimbursements',
          ),
        ]),
        _ProfileGroup(strings.dataAndPrivacy, [
          _option(context, strings.privacyCenter, LedgerGlyphs.eye, '/privacy'),
          _option(context, strings.dataCenter, LedgerGlyphs.book, '/backups'),
          _option(context, strings.cloudTitle, LedgerGlyphs.chart, '/webdav'),
          _option(
            context,
            strings.transferCsv,
            LedgerGlyphs.wallet,
            '/data-exchange',
          ),
        ]),
        _ProfileGroup(strings.appPreferences, [
          _option(
            context,
            strings.appearance,
            LedgerGlyphs.glass,
            '/preferences',
          ),
          _option(
            context,
            strings.androidServices,
            LedgerGlyphs.phone,
            '/android',
          ),
          _option(context, strings.aboutApp, LedgerGlyphs.book, '/about'),
          if (!kReleaseMode)
            _option(
              context,
              strings.playground,
              LedgerGlyphs.glass,
              '/playground',
            ),
        ]),
      ],
    );
  }

  Widget _option(
    BuildContext context,
    String label,
    Glyph glyph,
    String path,
  ) => LedgerOption(
    title: label,
    glyph: glyph,
    compact: true,
    onPressed: () => context.push(path),
  );
}

class _ProfileGroup extends StatelessWidget {
  const _ProfileGroup(this.title, this.rows);

  final String title;
  final List<Widget> rows;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: LedgerSpace.sm),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeading(title),
        for (final (index, row) in rows.indexed) ...[
          if (index != 0) const LedgerRule(),
          row,
        ],
      ],
    ),
  );
}

class AppearanceSettingsPage extends ConsumerWidget {
  const AppearanceSettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = ledgerCatalogProvider(context.strings.localeName);
    return LedgerScroll(
      heading: PageHeading(
        title: context.strings.appearance,
        compact: true,
        onBack: () => ledgerBack(context),
      ),
      children: [
        LedgerResult(
          value: ref.watch(provider),
          retry: () => ref.invalidate(provider),
          builder: (catalog) => AppearanceControls(catalog: catalog),
        ),
      ],
    );
  }
}

class RecyclePage extends ConsumerWidget {
  const RecyclePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.strings;
    final provider = ledgerCatalogProvider(strings.localeName);
    final catalog = ref.watch(provider);
    return LedgerScroll.slivers(
      bottomSpace: LedgerSpace.lg,
      slivers: [
        SliverToBoxAdapter(
          child: PageHeading(
            title: strings.recycleBin,
            eyebrow: catalog.value?.book.name,
            onBack: () => ledgerBack(context),
          ),
        ),
        LedgerResult.sliver(
          value: catalog,
          retry: () => ref.invalidate(provider),
          builder: (value) => _Activity(
            key: ValueKey(value.book.id),
            catalog: value,
            deleted: true,
          ),
        ),
      ],
    );
  }
}

class _CatalogPage extends ConsumerWidget {
  const _CatalogPage({required this.title, required this.content});
  final String title;
  final List<Widget> Function(BuildContext, LedgerCatalog) content;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = ledgerCatalogProvider(context.strings.localeName);
    final catalog = ref.watch(provider);
    return LedgerScroll(
      bottomSpace: LedgerDock.contentInset(context),
      children: [
        PageHeading(title: title, compact: true),
        LedgerResult(
          value: catalog,
          retry: () => ref.invalidate(provider),
          builder: (data) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: content(context, data),
          ),
        ),
      ],
    );
  }
}

void ledgerBack(BuildContext context) {
  if (context.canPop()) {
    context.pop();
  } else {
    context.go('/');
  }
}

class LedgerResult<T> extends StatelessWidget {
  const LedgerResult({
    super.key,
    required this.value,
    required this.builder,
    required this.retry,
  }) : _sliver = false;

  const LedgerResult.sliver({
    super.key,
    required this.value,
    required this.builder,
    required this.retry,
  }) : _sliver = true;

  final AsyncValue<T> value;
  final Widget Function(T) builder;
  final VoidCallback retry;
  final bool _sliver;

  Widget _status(Widget widget) =>
      _sliver ? SliverToBoxAdapter(child: widget) : widget;

  @override
  Widget build(BuildContext context) => value.when(
    data: builder,
    loading: () => _status(Text(context.strings.pleaseWait)),
    error: (_, _) => _status(
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(context.strings.loadFailure),
          const SizedBox(height: LedgerSpace.sm),
          LedgerButton(label: context.strings.retry, onPressed: retry),
        ],
      ),
    ),
  );
}

class _Activity extends ConsumerStatefulWidget {
  const _Activity({super.key, required this.catalog, this.deleted = false});
  final LedgerCatalog catalog;
  final bool deleted;

  @override
  ConsumerState<_Activity> createState() => _ActivityState();
}

class _ActivityState extends ConsumerState<_Activity> {
  final _boundaries = <TransactionCursor?>[null];

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final provider = ledgerActivityProvider((
      bookId: widget.catalog.book.id,
      before: _boundaries.last,
      deleted: widget.deleted,
    ));
    return LedgerResult.sliver(
      value: ref.watch(provider),
      retry: () => ref.invalidate(provider),
      builder: (data) {
        final entries = data.entries;
        final page = entries.take(ledgerPageSize).toList();
        final groups = <DateTime, List<TransactionSummary>>{};
        for (final entry in page) {
          final day = calendarDay(entry.cursor.occurredAt.toLocal()).start;
          groups.putIfAbsent(day, () => []).add(entry);
        }
        final rows = [
          for (final group in groups.entries) ...[
            (day: group.key, entry: null, first: false, last: false),
            for (final (index, entry) in group.value.indexed)
              (
                day: group.key,
                entry: entry,
                first: index == 0,
                last: index == group.value.length - 1,
              ),
          ],
        ];
        return SliverMainAxisGroup(
          slivers: [
            if (page.isEmpty)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: LedgerSpace.sm),
                  child: Text(
                    widget.deleted
                        ? strings.recycleEmpty
                        : strings.entriesEmpty,
                  ),
                ),
              ),
            SliverList.builder(
              itemCount: rows.length,
              itemBuilder: (context, index) {
                final row = rows[index];
                final entry = row.entry;
                if (entry == null) {
                  return _ActivityDay(
                    date: row.day,
                    totals: data.totals[row.day],
                    catalog: widget.catalog,
                  );
                }
                return DecoratedBox(
                  key: ValueKey('activity-row-${entry.cursor.id}'),
                  decoration: BoxDecoration(
                    color: context.tones.surface,
                    borderRadius: BorderRadius.vertical(
                      top: row.first ? LedgerSpace.tile.topLeft : Radius.zero,
                      bottom: row.last
                          ? LedgerSpace.tile.bottomLeft
                          : Radius.zero,
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: LedgerSpace.xs,
                    ),
                    child: Column(
                      children: [
                        if (!row.first) const LedgerRule(),
                        _ActivityRow(entry: entry, catalog: widget.catalog),
                      ],
                    ),
                  ),
                );
              },
            ),
            if (_boundaries.length > 1 || entries.length > ledgerPageSize)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.only(top: LedgerSpace.sm),
                  child: Wrap(
                    spacing: LedgerSpace.sm,
                    runSpacing: LedgerSpace.xs,
                    children: [
                      if (_boundaries.length > 1)
                        LedgerButton(
                          label: strings.previousPage,
                          onPressed: () => _changePage(_boundaries.removeLast),
                        ),
                      if (entries.length > ledgerPageSize)
                        LedgerButton(
                          label: strings.nextPage,
                          onPressed: () => _changePage(
                            () => _boundaries.add(page.last.cursor),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  void _changePage(VoidCallback update) {
    Scrollable.maybeOf(context)?.position.jumpTo(0);
    setState(update);
  }
}

class _ActivityDay extends StatelessWidget {
  const _ActivityDay({
    required this.date,
    required this.totals,
    required this.catalog,
  });
  final DateTime date;
  final BookTotals? totals;
  final LedgerCatalog catalog;

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final colors = context.tones;
    final weekdays = [
      strings.mon,
      strings.tue,
      strings.wed,
      strings.thu,
      strings.fri,
      strings.sat,
      strings.sun,
    ];
    final total = totals;
    String money(BigInt value) => visibleLedgerMoney(
      context,
      catalog.book.currency,
      value,
      strings.localeName,
    );
    return Padding(
      padding: const EdgeInsets.only(
        top: LedgerSpace.sm,
        bottom: LedgerSpace.xs,
      ),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        spacing: LedgerSpace.sm,
        runSpacing: LedgerSpace.xxs,
        children: [
          Semantics(
            header: true,
            child: Text(
              "${ledgerDay(date)} · ${weekdays[date.weekday - 1]}",
              style: LedgerType.label(colors.ink),
            ),
          ),
          if (total != null)
            Wrap(
              spacing: LedgerSpace.xs,
              children: [
                Text(
                  "${strings.income} ${money(total.income)}",
                  style: LedgerType.label(colors.positive),
                ),
                Text(
                  "${strings.expense} ${money(total.expense)}",
                  style: LedgerType.label(colors.warm),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

class _ActivityRow extends StatelessWidget {
  const _ActivityRow({required this.entry, required this.catalog});
  final TransactionSummary entry;
  final LedgerCatalog catalog;

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final reference = catalog.categoryProfiles[entry.categoryId];
    final profile =
        catalog.categoryProfiles[reference?.mergedId ?? entry.categoryId];
    final category = profile?.category;
    final parent = catalog.categories[profile?.parentId];
    final account = catalog.walletProfiles[entry.accountId]?.account;
    final amount = entry.amount;
    final kind = ledgerKind(strings, entry.kind);
    final positive =
        entry.kind == TransactionKind.income ||
        entry.kind == TransactionKind.refund;
    final expense = entry.kind == TransactionKind.expense;
    final label = (entry.memo ?? '').trim();
    final title = entry.kind == TransactionKind.refund
        ? kind
        : category == null
        ? kind
        : parent == null
        ? category.name
        : "${parent.name} · ${category.name}";
    final colors = context.tones;
    return LedgerOption(
      key: ValueKey(entry.cursor.id),
      title: title,
      subtitle: label.isEmpty ? null : label,
      glyph: profile != null
          ? ledgerSymbol(profile.decoration.symbol)
          : positive
          ? LedgerGlyphs.income
          : expense
          ? LedgerGlyphs.bag
          : LedgerGlyphs.wallet,
      iconColor: profile == null
          ? null
          : ledgerTint(context, profile.decoration.tint),
      trailing: Flexible(
        child: Align(
          alignment: AlignmentDirectional.centerEnd,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (amount != null)
                Text(
                  visibleLedgerMoney(
                    context,
                    amount.currency,
                    BigInt.from(
                      expense ? -amount.minor.abs() : amount.minor.abs(),
                    ),
                    strings.localeName,
                    positiveSign: positive,
                  ),
                  textAlign: TextAlign.end,
                  style: LedgerType.amount(
                    positive
                        ? colors.positive
                        : expense
                        ? colors.warm
                        : colors.ink,
                  ),
                ),
              if (account != null)
                Text(
                  account.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.end,
                  style: LedgerType.label(colors.muted),
                ),
            ],
          ),
        ),
      ),
      onPressed: () => context.push('/details/${entry.cursor.id}'),
    );
  }
}
