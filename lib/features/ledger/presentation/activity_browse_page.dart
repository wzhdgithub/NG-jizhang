import 'package:accounting/app/router/ledger_shared_surface.dart';
import 'package:accounting/features/ledger/presentation/ledger_details_route.dart';
import 'package:accounting/features/ledger/presentation/entry_context_menu.dart';
import 'package:accounting/features/ledger/domain/ledger.dart';
import 'package:accounting/design_system/components.dart';
import 'package:accounting/design_system/settings_controls.dart';
import 'package:accounting/design_system/ledger_dialog.dart';
import 'package:accounting/design_system/ledger_glyphs.dart';
import 'package:accounting/design_system/motion_section.dart';
import 'package:accounting/design_system/tokens.dart';
import 'package:accounting/features/ledger/application/ledger_view_models.dart';
import 'package:accounting/features/ledger/application/management_view_models.dart';
import 'package:accounting/features/ledger/data/drift_ledger_repository.dart';
import 'package:accounting/features/ledger/domain/ledger_management.dart';
import 'package:accounting/features/ledger/presentation/activity_bulk.dart';
import 'package:accounting/features/ledger/presentation/activity_calendar.dart';
import 'package:accounting/features/ledger/presentation/activity_filters.dart';
import 'package:accounting/features/ledger/presentation/activity_list.dart';
import 'package:accounting/features/ledger/presentation/ledger_format.dart';
import 'package:accounting/features/ledger/presentation/ledger_pages.dart';
import 'package:accounting/features/security/presentation/privacy_scope.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class ActivityBrowsePage extends ConsumerStatefulWidget {
  const ActivityBrowsePage({
    super.key,
    this.accountId,
    this.showCalendar = false,
    this.global = false,
    this.initialFilter,
  });
  final String? accountId;
  final bool showCalendar;
  final bool global;
  final ActivityFilter? initialFilter;

  @override
  ConsumerState<ActivityBrowsePage> createState() => _BrowseState();
}

class _BrowseState extends ConsumerState<ActivityBrowsePage> {
  late ActivityFilter? _filter = widget.initialFilter;
  final _pages = <ActivityCursor?>[null];
  final _selected = <String, ActivityHit>{};
  final _scroll = ScrollController();
  late var _calendar = widget.showCalendar;
  bool _bulk = false;
  String? _feedback;
  int _pageDirection = 0;

  void _update(ActivityFilter filter) {
    _backToTop();
    setState(() {
      _filter = filter;
      _pages
        ..clear()
        ..add(null);
      _selected.clear();
      _feedback = null;
      _pageDirection = 0;
    });
  }

  void _backToTop() {
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final scopedBook = widget.initialFilter?.bookId;
    final request = scopedBook == null
        ? ledgerCatalogProvider(strings.localeName)
        : catalogForBookProvider(scopedBook);
    final catalog = ref.watch(request);
    return LedgerScroll.slivers(
      controller: _scroll,
      heading: PageHeading(
        title: strings.browseActivity,
        onBack: () => ledgerBack(context),
        eyebrow: (_filter == null ? widget.global : _filter!.bookId == null)
            ? strings.allBooks
            : catalog.value?.book.name,
      ),
      slivers: [
        LedgerResult.sliver(
          value: catalog,
          retry: () => ref.invalidate(request),
          builder: (data) =>
              Consumer(builder: (context, viewRef, _) => _body(data, viewRef)),
        ),
      ],
    );
  }

  Widget _body(LedgerCatalog catalog, WidgetRef viewRef) {
    final strings = context.strings;
    final filter = _filter ??= ActivityFilter(
      bookId: widget.global ? null : catalog.book.id,
      accountId: widget.accountId,
    );
    final request = activitySearchProvider((
      filter: filter,
      after: _pages.last,
    ));
    final books =
        viewRef.watch(bookProfilesProvider).value ?? const <BookProfile>[];
    final tags =
        viewRef.watch(bookTagsProvider(catalog.book.id)).value ??
        const <LedgerTag>[];
    final range = filter.range;
    return SliverMainAxisGroup(
      slivers: [
        SliverToBoxAdapter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: LedgerSpace.xs,
                runSpacing: LedgerSpace.xs,
                children: [
                  LedgerButton(
                    label: filter.text.isEmpty ? strings.search : filter.text,
                    animateLabel: true,
                    glyph: LedgerGlyphs.book,
                    onPressed: () async {
                      final text = await askLedgerText(
                        context,
                        strings.queryText,
                        filter.text,
                      );
                      if (text != null && mounted) {
                        _update(filter.change(text: text.trim(), range: range));
                      }
                    },
                  ),
                  LedgerButton(
                    label: strings.filtersLabel,
                    onPressed: () async {
                      final next = await showActivityFilters(
                        context,
                        filter,
                        catalog,
                        tags,
                        books,
                      );
                      if (next != null && mounted) _update(next);
                    },
                  ),
                  LedgerButton(
                    label: range == null
                        ? strings.allDates
                        : _rangeLabel(range),
                    animateLabel: true,
                    glyph: LedgerGlyphs.calendar,
                    onPressed: () async {
                      final choice = await choosePeriod(context, range);
                      if (choice != null && mounted) {
                        _update(
                          filter.change(text: filter.text, range: choice.range),
                        );
                      }
                    },
                  ),
                  if (filter.bookId != null)
                    LedgerSwitch(
                      strings.calendar,
                      value: _calendar,
                      onChanged: (value) => setState(() => _calendar = value),
                    ),
                  LedgerButton(
                    label: strings.resetFilters,
                    onPressed: () => _update(
                      ActivityFilter(
                        bookId: widget.global ? null : catalog.book.id,
                        accountId: widget.accountId,
                      ),
                    ),
                  ),
                ],
              ),
              LedgerSection(
                child: _calendar && filter.bookId != null
                    ? Padding(
                        padding: const EdgeInsets.only(top: LedgerSpace.sm),
                        child: ActivityCalendar(
                          book: catalog.book,
                          filter: filter,
                          onDate: (range) => _update(
                            filter.change(text: filter.text, range: range),
                          ),
                        ),
                      )
                    : const SizedBox(width: double.infinity),
              ),
              LedgerSection(
                child: range != null && widget.initialFilter == null
                    ? _PeriodSummary(filter: filter, catalog: catalog)
                    : const SizedBox(width: double.infinity),
              ),
              const SizedBox(height: LedgerSpace.md),
              Wrap(
                spacing: LedgerSpace.xs,
                runSpacing: LedgerSpace.xs,
                children: [
                  LedgerButton(
                    label: _bulk ? strings.bulkDone : strings.bulkMode,
                    onPressed: () => setState(() {
                      _bulk = !_bulk;
                      _selected.clear();
                      _feedback = null;
                    }),
                  ),
                  LedgerSection(
                    child: !_bulk
                        ? const SizedBox.shrink()
                        : LedgerButton(
                            label:
                                '${strings.selectedPrefix} ${_selected.length}',
                            primary: true,
                            animateLabel: true,
                            onPressed: _selected.isEmpty
                                ? null
                                : () async {
                                    final actions = ref.read(
                                      managementActionsProvider,
                                    );
                                    final saved = await applyBulkActivity(
                                      context,
                                      catalog,
                                      books,
                                      _selected.values,
                                      actions,
                                    );
                                    if (saved && mounted) {
                                      _backToTop();
                                      setState(() {
                                        _selected.clear();
                                        _pages
                                          ..clear()
                                          ..add(null);
                                        _bulk = false;
                                        _feedback = strings.savedChanges;
                                        _pageDirection = 0;
                                      });
                                    }
                                  },
                          ),
                  ),
                ],
              ),
              LedgerMotionSwap(
                alignment: AlignmentDirectional.centerStart,
                child: _feedback == null
                    ? const SizedBox.shrink()
                    : Padding(
                        key: ValueKey(_feedback),
                        padding: const EdgeInsets.only(top: LedgerSpace.sm),
                        child: Semantics(
                          liveRegion: true,
                          child: Text(_feedback!),
                        ),
                      ),
              ),
              SectionHeading(
                strings.flow,
                trailing: orderLabel(strings, filter.order),
              ),
            ],
          ),
        ),
        LedgerResult.sliver(
          value: viewRef.watch(request),
          retainOnRefresh: true,
          retry: () => viewRef.invalidate(request),
          builder: (matches) => _results(
            matches,
            filter,
            drillCategory: widget.initialFilter?.categoryId == null
                ? null
                : catalog.categories[filter.categoryId]?.name,
          ),
        ),
      ],
    );
  }

  Widget _results(
    List<ActivityHit> matches,
    ActivityFilter filter, {
    required String? drillCategory,
  }) {
    final strings = context.strings;
    final hasNext = matches.length > ledgerPageSize;
    final page = matches.take(ledgerPageSize).toList();
    final byDate =
        filter.order == EntryOrder.newest || filter.order == EntryOrder.oldest;
    return SliverMainAxisGroup(
      slivers: [
        SliverToBoxAdapter(
          child: LedgerSection(
            child: page.isEmpty
                ? Text(strings.noResults)
                : const SizedBox.shrink(),
          ),
        ),
        ActivityList(
          key: ValueKey((filter, _pages.last)),
          items: page,
          identity: (hit) => hit.entry.cursor.id,
          pageDirection: _pageDirection,
          row: (context, index, hit) {
            final day = ledgerDay(hit.entry.cursor.occurredAt);
            final showDay =
                byDate &&
                (index == 0 ||
                    ledgerDay(page[index - 1].entry.cursor.occurredAt) != day);
            return Column(
              key: ValueKey(hit.entry.cursor.id),
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (showDay) SectionHeading(day),
                _row(hit, filter, byDate, drillCategory),
                const LedgerRule(),
              ],
            );
          },
        ),
        if (hasNext || _pages.length > 1)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.only(top: LedgerSpace.sm),
              child: Wrap(
                spacing: LedgerSpace.xs,
                runSpacing: LedgerSpace.xs,
                children: [
                  if (_pages.length > 1)
                    LedgerButton(
                      label: strings.previousPage,
                      onPressed: () {
                        _backToTop();
                        setState(() {
                          _pageDirection = -1;
                          _pages.removeLast();
                        });
                      },
                    ),
                  if (hasNext)
                    LedgerButton(
                      label: strings.nextPage,
                      onPressed: () {
                        final last = page.last;
                        _backToTop();
                        setState(() {
                          _pageDirection = 1;
                          _pages.add((
                            id: last.entry.cursor.id,
                            occurredAt: last.entry.cursor.occurredAt,
                            worth: last.worth,
                          ));
                        });
                      },
                    ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _row(
    ActivityHit hit,
    ActivityFilter filter,
    bool byDate,
    String? drillCategory,
  ) {
    final strings = context.strings;
    final entry = hit.entry;
    final kind = ledgerKind(strings, entry.kind);
    final id = entry.cursor.id;
    final category = drillCategory ?? hit.categoryName;
    final contribution = drillCategory == null
        ? null
        : hit.categoryContribution;
    final memo = entry.memo?.trim() ?? '';
    final amount = entry.amount;
    final display = amount == null
        ? '—'
        : visibleLedgerMoney(
            context,
            amount.currency,
            BigInt.from(entryDisplayMinor(entry.kind, amount.minor)),
            strings.localeName,
          );
    final selected = _selected.containsKey(id);
    final showBookValue =
        amount != null &&
        amount.currency != hit.bookCurrency &&
        (filter.minimum != null || filter.maximum != null || !byDate);
    final glyph = switch (entry.kind) {
      TransactionKind.expense => LedgerGlyphs.bag,
      TransactionKind.income || TransactionKind.refund => LedgerGlyphs.income,
      TransactionKind.transfer => LedgerGlyphs.transfer,
      _ => LedgerGlyphs.wallet,
    };
    return Semantics(
      selected: _bulk ? selected : null,
      child: AnimatedContainer(
        duration: LedgerMotion.duration(context, LedgerMotion.quick),
        curve: LedgerMotion.enter,
        decoration: BoxDecoration(
          color: selected ? context.tones.highlight : const Color(0x00000000),
          borderRadius: LedgerSpace.tile,
        ),
        child: LedgerOption(
          key: ValueKey('browse-$id'),
          title: category ?? kind,
          subtitle: [
            if (filter.bookId == null) hit.bookName,
            byDate
                ? ledgerTime(entry.cursor.occurredAt)
                : ledgerDate(entry.cursor.occurredAt),
            kind,
          ].join(' · '),
          subtitleSuffix: memo.isEmpty ? null : memo,
          glyph: selected ? LedgerGlyphs.add : glyph,
          iconColor: selected ? context.tones.accent : null,
          titleFlex: 3,
          adaptiveTrailing: Align(
            alignment: AlignmentDirectional.centerEnd,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                LedgerSharedElement(
                  LedgerSharedSlot.amount,
                  child: LedgerMotionAmount(
                    contribution == null
                        ? display
                        : '${strings.billAmount} · $display',
                    style: LedgerType.amount(context.tones.ink),
                    animate: !AmountPrivacy.hides(context),
                    textAlign: TextAlign.end,
                  ),
                ),
                if (contribution != null)
                  Text(
                    '${strings.categoryContribution} · ${visibleLedgerMoney(context, hit.bookCurrency, BigInt.from(contribution), strings.localeName)}',
                    style: LedgerType.label(context.tones.muted),
                    textAlign: TextAlign.end,
                  ),
                if (showBookValue)
                  Text(
                    visibleLedgerMoney(
                      context,
                      hit.bookCurrency,
                      BigInt.from(hit.worth),
                      strings.localeName,
                    ),
                    style: LedgerType.label(context.tones.muted),
                    textAlign: TextAlign.end,
                  ),
              ],
            ),
          ),
          onOpen: _bulk
              ? null
              : (origin) => openLedgerDetails(
                  context,
                  id,
                  origin,
                  preview: (
                    title: hit.categoryName ?? kind,
                    glyph: glyph,
                    tint: null,
                    amount: amount,
                    kind: entry.kind,
                  ),
                ),
          onContextMenu: _bulk
              ? null
              : (anchor, press) => showEntryContextMenu(anchor, id, press),
          onPressed: !_bulk
              ? null
              : () {
                  setState(() {
                    if (_selected.remove(id) == null &&
                        _selected.length < 200) {
                      _selected[id] = hit;
                    }
                  });
                },
        ),
      ),
    );
  }
}

String _rangeLabel(DateRange range) {
  final first = ledgerDay(range.start);
  final last = ledgerDay(
    DateTime(range.end.year, range.end.month, range.end.day - 1),
  );
  return first == last ? first : '$first – $last';
}

class _PeriodSummary extends ConsumerWidget {
  const _PeriodSummary({required this.catalog, required this.filter});
  final LedgerCatalog catalog;
  final ActivityFilter filter;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.strings;
    final request = activityTotalsProvider(filter);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeading(strings.rangeSummary),
        LedgerResult(
          value: ref
              .watch(request)
              .whenData(
                (value) => value.isEmpty && filter.bookId != null
                    ? {
                        catalog.book.currency: (
                          income: BigInt.zero,
                          expense: BigInt.zero,
                        ),
                      }
                    : value,
              ),
          retry: () => ref.invalidate(request),
          retainOnRefresh: true,
          builder: (sums) => Column(
            children: [
              if (sums.isEmpty) Text(strings.noResults),
              for (final item in sums.entries) ...[
                DetailValue(
                  '${strings.income} · ${item.key.code}',
                  visibleLedgerMoney(
                    context,
                    item.key,
                    item.value.income,
                    strings.localeName,
                  ),
                  animateValue: true,
                  monetary: true,
                ),
                DetailValue(
                  '${strings.expense} · ${item.key.code}',
                  visibleLedgerMoney(
                    context,
                    item.key,
                    item.value.expense,
                    strings.localeName,
                  ),
                  animateValue: true,
                  monetary: true,
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}
