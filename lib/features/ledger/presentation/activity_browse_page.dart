import 'package:accounting/design_system/components.dart';
import 'package:accounting/design_system/ledger_dialog.dart';
import 'package:accounting/design_system/ledger_glyphs.dart';
import 'package:accounting/design_system/tokens.dart';
import 'package:accounting/features/ledger/application/ledger_view_models.dart';
import 'package:accounting/features/ledger/application/management_view_models.dart';
import 'package:accounting/features/ledger/data/drift_ledger_repository.dart';
import 'package:accounting/features/ledger/domain/ledger_management.dart';
import 'package:accounting/features/ledger/presentation/activity_bulk.dart';
import 'package:accounting/features/ledger/presentation/activity_calendar.dart';
import 'package:accounting/features/ledger/presentation/activity_filters.dart';
import 'package:accounting/features/ledger/presentation/ledger_format.dart';
import 'package:accounting/features/ledger/presentation/ledger_pages.dart';
import 'package:accounting/features/ledger/presentation/management_components.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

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

  void _update(ActivityFilter filter) {
    _backToTop();
    setState(() {
      _filter = filter;
      _pages
        ..clear()
        ..add(null);
      _selected.clear();
      _feedback = null;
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
      slivers: [
        SliverToBoxAdapter(
          child: PageHeading(
            title: strings.browseActivity,
            onBack: () => ledgerBack(context),
            eyebrow: (_filter == null ? widget.global : _filter!.bookId == null)
                ? strings.allBooks
                : catalog.value?.book.name,
          ),
        ),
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
                    CheckAction(
                      strings.calendar,
                      selected: _calendar,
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
              if (_calendar && filter.bookId != null) ...[
                const SizedBox(height: LedgerSpace.sm),
                ActivityCalendar(
                  book: catalog.book,
                  onDate: (range) =>
                      _update(filter.change(text: filter.text, range: range)),
                ),
              ],
              if (range != null && widget.initialFilter == null)
                _PeriodSummary(
                  catalog: catalog,
                  range: range,
                  global: filter.bookId == null,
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
                  if (_bulk)
                    LedgerButton(
                      label: '${strings.selectedPrefix} ${_selected.length}',
                      primary: true,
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
                                });
                              }
                            },
                    ),
                ],
              ),
              if (_feedback != null)
                Padding(
                  padding: const EdgeInsets.only(top: LedgerSpace.sm),
                  child: Semantics(liveRegion: true, child: Text(_feedback!)),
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
          retry: () => viewRef.invalidate(request),
          builder: (matches) => _results(matches, catalog, filter),
        ),
      ],
    );
  }

  Widget _results(
    List<ActivityHit> matches,
    LedgerCatalog catalog,
    ActivityFilter filter,
  ) {
    final strings = context.strings;
    final hasNext = matches.length > ledgerPageSize;
    final page = matches.take(ledgerPageSize).toList();
    final byDate =
        filter.order == EntryOrder.newest || filter.order == EntryOrder.oldest;
    return SliverMainAxisGroup(
      slivers: [
        if (page.isEmpty) SliverToBoxAdapter(child: Text(strings.noResults)),
        SliverList.builder(
          itemCount: page.length,
          itemBuilder: (context, index) {
            final hit = page[index];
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
                _row(hit, catalog, filter.bookId == null, byDate),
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
                        setState(_pages.removeLast);
                      },
                    ),
                  if (hasNext)
                    LedgerButton(
                      label: strings.nextPage,
                      onPressed: () {
                        final last = page.last;
                        _backToTop();
                        setState(
                          () => _pages.add((
                            id: last.entry.cursor.id,
                            occurredAt: last.entry.cursor.occurredAt,
                            worth: last.worth,
                          )),
                        );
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
    LedgerCatalog catalog,
    bool global,
    bool byDate,
  ) {
    final strings = context.strings;
    final entry = hit.entry;
    final kind = ledgerKind(strings, entry.kind);
    final id = entry.cursor.id;
    final category = catalog.categories[entry.categoryId]?.name;
    final amount = entry.amount;
    final display = amount == null
        ? '—'
        : visibleLedgerMoney(
            context,
            amount.currency,
            BigInt.from(amount.minor).abs(),
            strings.localeName,
          );
    final selected = _selected.containsKey(id);
    return Semantics(
      selected: _bulk ? selected : null,
      child: LedgerOption(
        key: ValueKey('browse-$id'),
        title: entry.memo?.trim().isNotEmpty == true
            ? entry.memo!.trim()
            : category ?? kind,
        subtitle: [
          if (global) hit.bookName,
          if (!byDate) ledgerDay(entry.cursor.occurredAt),
          kind,
        ].join(' · '),
        glyph: selected ? LedgerGlyphs.add : LedgerGlyphs.book,
        iconColor: selected ? context.tones.accent : null,
        trailing: Flexible(
          child: Align(
            alignment: AlignmentDirectional.centerEnd,
            child: Text(
              display,
              style: LedgerType.amount(context.tones.ink),
              textAlign: TextAlign.end,
            ),
          ),
        ),
        onPressed: () {
          if (!_bulk) {
            context.push('/details/$id');
            return;
          }
          setState(() {
            if (_selected.remove(id) == null && _selected.length < 200) {
              _selected[id] = hit;
            }
          });
        },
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
  const _PeriodSummary({
    required this.catalog,
    required this.range,
    required this.global,
  });
  final LedgerCatalog catalog;
  final DateRange range;
  final bool global;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.strings;
    final book = catalog.book;
    final local = rangeTotalsProvider((bookId: book.id, range: range));
    final all = crossBookTotalsProvider(range);
    final value = global
        ? ref.watch(all)
        : ref.watch(local).whenData((value) => {book.currency: value});
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeading(strings.rangeSummary),
        LedgerResult(
          value: value,
          retry: () {
            if (global) {
              ref.invalidate(all);
            } else {
              ref.invalidate(local);
            }
          },
          builder: (sums) => Column(
            children: [
              for (final item in sums.entries) ...[
                DetailValue(
                  '${strings.income} · ${item.key.code}',
                  visibleLedgerMoney(
                    context,
                    item.key,
                    item.value.income,
                    strings.localeName,
                  ),
                ),
                DetailValue(
                  '${strings.expense} · ${item.key.code}',
                  visibleLedgerMoney(
                    context,
                    item.key,
                    item.value.expense,
                    strings.localeName,
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}
