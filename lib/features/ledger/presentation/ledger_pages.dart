import 'package:accounting/app/router/ledger_shared_surface.dart';
import 'package:accounting/features/ledger/presentation/ledger_details_route.dart';
import 'package:accounting/design_system/ledger_dialog.dart';
import 'package:accounting/features/auto_entry/application/android_features.dart';
import 'package:accounting/features/ledger/application/management_view_models.dart';
import 'package:accounting/design_system/appearance_controls.dart';
import 'package:accounting/design_system/components.dart';
import 'package:accounting/design_system/glass/ledger_dock.dart';
import 'package:accounting/design_system/ledger_glyphs.dart';
import 'package:accounting/design_system/motion_section.dart';
import 'package:accounting/design_system/tokens.dart';
import 'package:accounting/features/ledger/application/ledger_view_models.dart';
import 'package:accounting/features/ledger/data/drift_ledger_repository.dart';
import 'package:accounting/features/ledger/domain/ledger.dart';
import 'package:accounting/features/ledger/domain/ledger_management.dart';
import 'package:accounting/features/ledger/presentation/dashboard_overview.dart';
import 'package:accounting/features/ledger/presentation/activity_list.dart';
import 'package:accounting/features/ledger/presentation/management_components.dart';
import 'package:accounting/features/ledger/presentation/ledger_format.dart';
import 'package:accounting/features/ledger/presentation/budget_page.dart';
import 'package:accounting/features/security/presentation/privacy_page.dart';
import 'package:accounting/features/security/presentation/privacy_scope.dart';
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
    final books = ref.watch(bookProfilesProvider);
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
                  onPressed: () async {
                    final profiles = books.value;
                    if (profiles == null || profiles.length <= 1) {
                      await context.push('/books');
                      return;
                    }
                    final selected = await selectLedgerOption<String>(
                      context,
                      strings.manageBooks,
                      [
                        for (final item in profiles)
                          (
                            item.book.id,
                            '${item.book.name} · ${item.book.currency.code}',
                          ),
                      ],
                      isSelected: (id) => id == catalog.value?.book.id,
                    );
                    if (selected == null ||
                        !context.mounted ||
                        selected == catalog.value?.book.id) {
                      return;
                    }
                    try {
                      await ref
                          .read(managementActionsProvider)
                          .selectBook(selected);
                    } catch (error) {
                      if (!context.mounted) return;
                      await showLedgerDialog<void>(
                        context,
                        title: strings.manageBooks,
                        body: (context) => LedgerFormError(
                          ledgerProblem(context.strings, error),
                        ),
                      );
                    }
                  },
                  child: Row(
                    children: [
                      GlyphIcon(
                        LedgerGlyphs.book,
                        color: colors.accent,
                        size: 23,
                      ),
                      const SizedBox(width: LedgerSpace.xs),
                      Expanded(
                        child: LedgerMotionSwap(
                          alignment: AlignmentDirectional.centerStart,
                          child: Text(
                            catalog.value?.book.name ?? strings.ledger,
                            key: ValueKey(catalog.value?.book.id),
                            style: LedgerType.section(colors.ink),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                      GlyphIcon(
                        Glyphs.chevronDown,
                        color: colors.muted,
                        size: 16,
                      ),
                      const SizedBox(width: LedgerSpace.xs),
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
                quiet: true,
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
                  padding: const EdgeInsets.only(top: LedgerSpace.xs),
                  child: Row(
                    children: [
                      Expanded(
                        child: SectionHeading(strings.dashboardActivity),
                      ),
                      LedgerButton(
                        label: strings.filtersLabel,
                        glyph: LedgerGlyphs.filter,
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

class LiveProfilePage extends ConsumerWidget {
  const LiveProfilePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.strings;
    final pending = ref.watch(pendingCaptureCountProvider).value ?? 0;
    final books = ref.watch(bookProfilesProvider).value;
    return _CatalogPage(
      title: strings.profile,
      content: (context, catalog) => [
        _ProfileSummary(bookName: catalog.book.name, bookCount: books?.length),
        const SizedBox(height: LedgerSpace.sm),
        _ProfileGroup(strings.bookAndBudget, [
          BudgetShortcut(book: catalog.book),
          _option(
            context,
            strings.captureTitle,
            LedgerGlyphs.inbox,
            '/capture',
            subtitle: pending > 0 ? strings.pendingEntryCount(pending) : null,
            pending: pending > 0,
          ),
          _option(
            context,
            strings.manageBooks,
            LedgerGlyphs.book,
            '/books',
            subtitle: catalog.book.name,
          ),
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
            strings.recurringEntries,
            LedgerGlyphs.calendar,
            '/recurring',
          ),
          _option(
            context,
            strings.entryTemplates,
            LedgerGlyphs.copy,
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
          _option(
            context,
            strings.dataCenter,
            LedgerGlyphs.archive,
            '/backups',
          ),
          _option(context, strings.cloudTitle, LedgerGlyphs.cloud, '/webdav'),
          _option(
            context,
            strings.transferCsv,
            LedgerGlyphs.transfer,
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
          _option(context, strings.aboutApp, LedgerGlyphs.info, '/about'),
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
    String path, {
    String? subtitle,
    bool pending = false,
  }) => LedgerOption(
    title: label,
    subtitle: subtitle,
    glyph: glyph,
    iconColor: pending ? context.tones.warm : null,
    onPressed: () => context.push(path),
  );
}

class _ProfileSummary extends StatelessWidget {
  const _ProfileSummary({required this.bookName, required this.bookCount});

  final String bookName;
  final int? bookCount;

  @override
  Widget build(BuildContext context) {
    final colors = context.tones;
    return ColoredBox(
      color: const Color(0x00000000),
      child: prism.PressSurface(
        fill: colors.balance,
        shape: RoundedRectangleBorder(borderRadius: LedgerSpace.panel),
        padding: const EdgeInsets.all(LedgerSpace.md),
        onPressed: () => context.push('/books'),
        child: Row(
          children: [
            DecoratedBox(
              decoration: BoxDecoration(
                color: colors.balanceInk.withValues(alpha: .12),
                shape: BoxShape.circle,
              ),
              child: Padding(
                padding: const EdgeInsets.all(LedgerSpace.sm),
                child: GlyphIcon(
                  LedgerGlyphs.book,
                  color: colors.balanceInk,
                  size: 24,
                ),
              ),
            ),
            const SizedBox(width: LedgerSpace.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(bookName, style: LedgerType.section(colors.balanceInk)),
                  if (bookCount != null)
                    Text(
                      context.strings.profileBooks(bookCount!),
                      style: LedgerType.label(colors.balanceMuted),
                    ),
                ],
              ),
            ),
            const SizedBox(width: LedgerSpace.xs),
            GlyphIcon(
              Glyphs.chevronForward,
              color: colors.balanceInk,
              size: 18,
            ),
          ],
        ),
      ),
    );
  }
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
        LedgerPanel(
          inset: const EdgeInsets.symmetric(horizontal: LedgerSpace.sm),
          child: Column(
            children: [
              for (final (index, row) in rows.indexed) ...[
                if (index != 0) const LedgerRule(),
                row,
              ],
            ],
          ),
        ),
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
        PageHeading(title: title),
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
    this.retainOnRefresh = false,
  }) : _sliver = false;

  const LedgerResult.sliver({
    super.key,
    required this.value,
    required this.builder,
    required this.retry,
    this.retainOnRefresh = false,
  }) : _sliver = true;

  final AsyncValue<T> value;
  final Widget Function(T) builder;
  final VoidCallback retry;
  final bool retainOnRefresh;
  final bool _sliver;

  Widget _status(BuildContext context, Widget widget) {
    final child = TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: LedgerMotion.duration(context, LedgerMotion.quick),
      curve: LedgerMotion.enter,
      builder: (context, progress, child) => Opacity(
        opacity: progress,
        child: Transform.translate(
          offset: Offset(0, 4 * (1 - progress)),
          transformHitTests: false,
          child: child,
        ),
      ),
      child: Semantics(liveRegion: true, child: widget),
    );
    return _sliver ? SliverToBoxAdapter(child: child) : child;
  }

  @override
  Widget build(BuildContext context) => value.when(
    skipLoadingOnReload: retainOnRefresh,
    data: builder,
    loading: () => _status(context, Text(context.strings.pleaseWait)),
    error: (_, _) => _status(
      context,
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
  var _direction = 0;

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
      retainOnRefresh: true,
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
            SliverToBoxAdapter(
              child: LedgerSection(
                child: page.isNotEmpty
                    ? const SizedBox.shrink()
                    : Padding(
                        padding: const EdgeInsets.symmetric(
                          vertical: LedgerSpace.sm,
                        ),
                        child: Text(
                          widget.deleted
                              ? strings.recycleEmpty
                              : strings.entriesEmpty,
                        ),
                      ),
              ),
            ),
            ActivityList(
              key: ValueKey(_boundaries.last),
              items: rows,
              pageDirection: _direction,
              identity: (row) => row.entry?.cursor.id ?? row.day,
              row: (context, index, row) {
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
                        _ActivityRow(
                          entry: entry,
                          catalog: widget.catalog,
                          shared: !widget.deleted,
                        ),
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
                          onPressed: () =>
                              _changePage(-1, _boundaries.removeLast),
                        ),
                      if (entries.length > ledgerPageSize)
                        LedgerButton(
                          label: strings.nextPage,
                          onPressed: () => _changePage(
                            1,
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

  void _changePage(int direction, VoidCallback update) {
    Scrollable.maybeOf(context)?.position.jumpTo(0);
    setState(() {
      _direction = direction;
      update();
    });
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
                LedgerMotionAmount(
                  "${strings.income} ${money(total.income)}",
                  style: LedgerType.label(colors.positive),
                  animate: !AmountPrivacy.hides(context),
                ),
                LedgerMotionAmount(
                  "${strings.expense} ${money(total.expense)}",
                  style: LedgerType.label(colors.warm),
                  animate: !AmountPrivacy.hides(context),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

class _ActivityRow extends StatelessWidget {
  const _ActivityRow({
    required this.entry,
    required this.catalog,
    required this.shared,
  });
  final TransactionSummary entry;
  final LedgerCatalog catalog;
  final bool shared;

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
      coveredBottom: shared ? LedgerDock.contentInset(context) : 0,
      sharedBackground: colors.surface,
      title: title,
      subtitle: label.isEmpty ? account?.name : label,
      subtitleSuffix: label.isEmpty ? null : account?.name,
      chevronWithTrailing: true,
      titleFlex: 3,
      dense: true,
      glyph: profile != null
          ? ledgerSymbol(profile.decoration.symbol)
          : positive
          ? LedgerGlyphs.income
          : expense
          ? LedgerGlyphs.bag
          : entry.kind == TransactionKind.transfer
          ? LedgerGlyphs.transfer
          : LedgerGlyphs.wallet,
      iconColor: profile == null
          ? null
          : ledgerTint(context, profile.decoration.tint),
      trailing: Flexible(
        flex: 2,
        child: Align(
          alignment: AlignmentDirectional.centerEnd,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (amount != null)
                LedgerSharedElement(
                  LedgerSharedSlot.amount,
                  child: LedgerMotionAmount(
                    visibleLedgerMoney(
                      context,
                      amount.currency,
                      BigInt.from(entryDisplayMinor(entry.kind, amount.minor)),
                      strings.localeName,
                      positiveSign: positive,
                    ),
                    textAlign: TextAlign.end,
                    animate: !AmountPrivacy.hides(context),
                    style: LedgerType.amount(
                      positive
                          ? colors.positive
                          : expense
                          ? colors.warm
                          : colors.ink,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
      onOpen: (origin) => openLedgerDetails(context, entry.cursor.id, origin),
    );
  }
}
