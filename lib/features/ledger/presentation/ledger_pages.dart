import 'package:accounting/design_system/appearance_controls.dart';
import 'package:accounting/design_system/components.dart';
import 'package:accounting/design_system/glass/ledger_dock.dart';
import 'package:accounting/design_system/ledger_glyphs.dart';
import 'package:accounting/design_system/tokens.dart';
import 'package:accounting/features/ledger/application/ledger_view_models.dart';
import 'package:accounting/features/ledger/data/drift_ledger_repository.dart';
import 'package:accounting/features/ledger/domain/ledger.dart';
import 'package:accounting/features/ledger/presentation/ledger_format.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

class LiveDashboardPage extends StatelessWidget {
  const LiveDashboardPage({super.key});

  @override
  Widget build(BuildContext context) => _CatalogPage(
    title: context.strings.ledger,
    content: (context, catalog) => [
      _MonthSummary(catalog),
      SectionHeading(context.strings.flow),
      Wrap(
        spacing: LedgerSpace.xs,
        runSpacing: LedgerSpace.xs,
        children: [
          LedgerButton(
            label: context.strings.search,
            onPressed: () => context.push('/activity?global=true'),
          ),
          LedgerButton(
            label: context.strings.calendar,
            glyph: LedgerGlyphs.calendar,
            onPressed: () => context.push('/activity?calendar=true'),
          ),
          LedgerButton(
            label: context.strings.filtersLabel,
            onPressed: () => context.push('/activity'),
          ),
        ],
      ),
      _Activity(key: ValueKey(catalog.book.id), catalog: catalog),
    ],
  );
}

class LiveStatisticsPage extends StatelessWidget {
  const LiveStatisticsPage({super.key});

  @override
  Widget build(BuildContext context) => _CatalogPage(
    title: context.strings.statistics,
    content: (context, catalog) => [_MonthSummary(catalog)],
  );
}

class LiveProfilePage extends StatelessWidget {
  const LiveProfilePage({super.key});

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    return _CatalogPage(
      title: strings.profile,
      content: (context, _) => [
        LedgerOption(
          title: strings.manageBooks,
          glyph: LedgerGlyphs.book,
          onPressed: () => context.push('/books'),
        ),
        const LedgerRule(),
        LedgerOption(
          title: strings.manageCategories,
          glyph: LedgerGlyphs.bag,
          onPressed: () => context.push('/categories'),
        ),
        const LedgerRule(),
        LedgerOption(
          title: strings.manageTags,
          glyph: LedgerGlyphs.chart,
          onPressed: () => context.push('/tags'),
        ),
        const LedgerRule(),
        LedgerOption(
          title: strings.recycleBin,
          glyph: LedgerGlyphs.delete,
          onPressed: () => context.push('/recycle'),
        ),
        const LedgerRule(),
        LedgerOption(
          title: strings.playground,
          glyph: LedgerGlyphs.glass,
          onPressed: () => context.push('/playground'),
        ),
        SectionHeading(strings.appearance),
        const AppearanceControls(),
      ],
    );
  }
}

class RecyclePage extends StatelessWidget {
  const RecyclePage({super.key});

  @override
  Widget build(BuildContext context) => _CatalogPage(
    title: context.strings.recycleBin,
    standalone: true,
    content: (context, catalog) => [
      _Activity(
        key: ValueKey(catalog.book.id),
        catalog: catalog,
        deleted: true,
      ),
    ],
  );
}

class _CatalogPage extends ConsumerWidget {
  const _CatalogPage({
    required this.title,
    required this.content,
    this.standalone = false,
  });
  final String title;
  final List<Widget> Function(BuildContext, LedgerCatalog) content;
  final bool standalone;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = ledgerCatalogProvider(context.strings.localeName);
    final catalog = ref.watch(provider);
    return LedgerScroll(
      bottomSpace: standalone
          ? LedgerSpace.lg
          : LedgerDock.contentInset(context),
      children: [
        PageHeading(
          title: title,
          eyebrow: catalog.value?.book.name,
          onBack: standalone ? () => ledgerBack(context) : null,
        ),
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
  });
  final AsyncValue<T> value;
  final Widget Function(T) builder;
  final VoidCallback retry;

  @override
  Widget build(BuildContext context) => value.when(
    data: builder,
    loading: () => Text(context.strings.pleaseWait),
    error: (_, _) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(context.strings.loadFailure),
        const SizedBox(height: LedgerSpace.sm),
        LedgerButton(label: context.strings.retry, onPressed: retry),
      ],
    ),
  );
}

class _MonthSummary extends ConsumerWidget {
  const _MonthSummary(this.catalog);
  final LedgerCatalog catalog;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.strings;
    final colors = context.tones;
    final provider = ledgerMonthProvider(catalog.book.id);
    String amount(BigInt minor) =>
        ledgerMoney(catalog.book.currency, minor, strings.localeName);
    return LedgerResult(
      value: ref.watch(provider),
      retry: () => ref.invalidate(provider),
      builder: (totals) => Column(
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
                    strings.netCash,
                    style: LedgerType.body(colors.balanceInk),
                  ),
                  const SizedBox(height: LedgerSpace.xs),
                  Text(
                    amount(totals.income - totals.expense),
                    style: LedgerType.amount(colors.balanceInk, size: 34),
                  ),
                ],
              ),
            ),
          ),
          DetailValue(strings.income, amount(totals.income)),
          DetailValue(strings.expense, amount(totals.expense)),
        ],
      ),
    );
  }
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
    return LedgerResult(
      value: ref.watch(provider),
      retry: () => ref.invalidate(provider),
      builder: (entries) {
        final page = entries.take(ledgerPageSize).toList();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (page.isEmpty) ...[
              Text(
                widget.deleted ? strings.recycleEmpty : strings.entriesEmpty,
              ),
              if (!widget.deleted && _boundaries.length == 1) ...[
                const SizedBox(height: LedgerSpace.sm),
                LedgerButton(
                  label: strings.quickEntry,
                  primary: true,
                  onPressed: () => context.push('/entry'),
                ),
              ],
            ],
            for (var index = 0; index < page.length; index++) ...[
              if (index == 0 ||
                  ledgerDay(page[index - 1].cursor.occurredAt) !=
                      ledgerDay(page[index].cursor.occurredAt))
                SectionHeading(ledgerDay(page[index].cursor.occurredAt)),
              _ActivityRow(entry: page[index], catalog: widget.catalog),
              const LedgerRule(),
            ],
            if (_boundaries.length > 1 || entries.length > ledgerPageSize)
              Padding(
                padding: const EdgeInsets.only(top: LedgerSpace.sm),
                child: Wrap(
                  spacing: LedgerSpace.sm,
                  runSpacing: LedgerSpace.xs,
                  children: [
                    if (_boundaries.length > 1)
                      LedgerButton(
                        label: strings.previousPage,
                        onPressed: () => setState(_boundaries.removeLast),
                      ),
                    if (entries.length > ledgerPageSize)
                      LedgerButton(
                        label: strings.nextPage,
                        onPressed: () {
                          setState(() => _boundaries.add(page.last.cursor));
                          Scrollable.maybeOf(context)?.position.jumpTo(0);
                        },
                      ),
                  ],
                ),
              ),
          ],
        );
      },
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
    final category =
        catalog.categories[reference?.mergedId ?? entry.categoryId];
    final account = catalog.accounts
        .where((item) => item.id == entry.accountId)
        .firstOrNull;
    final amount = entry.amount;
    final kind = ledgerKind(strings, entry.kind);
    final positive =
        entry.kind == TransactionKind.income ||
        entry.kind == TransactionKind.refund;
    final expense = entry.kind == TransactionKind.expense;
    final label = (entry.memo ?? '').trim();
    final title = entry.kind == TransactionKind.refund
        ? kind
        : category?.name ?? kind;
    return LedgerOption(
      key: ValueKey(entry.cursor.id),
      title: title,
      subtitle: label.isNotEmpty ? label : account?.name,
      glyph: positive
          ? LedgerGlyphs.income
          : expense
          ? LedgerGlyphs.bag
          : LedgerGlyphs.wallet,
      trailing: amount == null
          ? null
          : Flexible(
              child: Text(
                ledgerMoney(
                  amount.currency,
                  BigInt.from(
                    expense ? -amount.minor.abs() : amount.minor.abs(),
                  ),
                  strings.localeName,
                  positiveSign: positive,
                ),
                textAlign: TextAlign.end,
                style: LedgerType.amount(
                  positive ? context.tones.accent : context.tones.ink,
                ),
              ),
            ),
      onPressed: () => context.push('/details/${entry.cursor.id}'),
    );
  }
}
