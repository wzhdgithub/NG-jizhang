import 'package:accounting/design_system/components.dart';
import 'package:accounting/design_system/tokens.dart';
import 'package:accounting/features/prototype/ledger/dashboard_page.dart';
import 'package:accounting/features/prototype/ledger/entry_rows.dart';
import 'package:accounting/features/prototype/sample_ledger.dart';
import 'package:flutter/services.dart' show TextInputAction;
import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';
import 'package:prism_ui/icons/glyph_icon.dart';
import 'package:prism_ui/icons/glyphs.dart';

class EntryDetailsPage extends StatelessWidget {
  const EntryDetailsPage({super.key, required this.entry});
  final SampleEntry entry;

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final colors = context.tones;
    return LedgerScroll(
      children: [
        PageHeading(
          title: strings.details,
          eyebrow: strings.previewData,
          onBack: context.pop,
        ),
        Text(entry.label(strings), style: LedgerType.section(colors.ink)),
        const SizedBox(height: LedgerSpace.xs),
        Text(
          SampleLedger.money(strings, entry.cents, signed: true),
          style: LedgerType.amount(
            entry.cents > 0 ? colors.positive : colors.ink,
            size: 40,
            emphasized: true,
          ),
        ),
        const SizedBox(height: LedgerSpace.lg),
        DetailValue(strings.category, entry.category.label(strings)),
        DetailValue(strings.wallet, entry.account.label(strings)),
        DetailValue(
          strings.date,
          '${SampleLedger.day(strings, entry.day)} · ${entry.time}',
        ),
      ],
    );
  }
}

class DayActivityPage extends StatelessWidget {
  const DayActivityPage({super.key, required this.day});
  final int day;

  @override
  Widget build(BuildContext context) => LedgerScroll(
    children: [
      PageHeading(
        title: SampleLedger.day(context.strings, day),
        eyebrow: context.strings.previewData,
        onBack: context.pop,
      ),
      EntryRows(entries: SampleEntry.values.where((entry) => entry.day == day)),
    ],
  );
}

class BudgetPage extends StatelessWidget {
  const BudgetPage({super.key});

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final colors = context.tones;
    return LedgerScroll(
      children: [
        PageHeading(
          title: strings.remainingBudget,
          eyebrow: strings.previewData,
          onBack: context.pop,
        ),
        Text(strings.budgetLeft, style: LedgerType.label(colors.muted)),
        const SizedBox(height: LedgerSpace.xs),
        Text(
          SampleLedger.money(
            strings,
            SampleLedger.budget - SampleLedger.expenses,
          ),
          style: LedgerType.amount(colors.ink, size: 40, emphasized: true),
        ),
        const SizedBox(height: LedgerSpace.lg),
        const BudgetProgress(),
        const SizedBox(height: LedgerSpace.lg),
        DetailValue(
          strings.budgetUsed,
          SampleLedger.money(strings, SampleLedger.expenses),
        ),
        DetailValue(
          strings.budgetTotal,
          SampleLedger.money(strings, SampleLedger.budget),
        ),
      ],
    );
  }
}

class SearchEntriesPage extends StatefulWidget {
  const SearchEntriesPage({super.key});

  @override
  State<SearchEntriesPage> createState() => _SearchEntriesPageState();
}

class _SearchEntriesPageState extends State<SearchEntriesPage> {
  final _controller = TextEditingController();
  final _focus = FocusNode();

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final colors = context.tones;
    return LayoutBuilder(
      builder: (context, constraints) => SizedBox(
        height:
            (constraints.maxHeight - MediaQuery.viewInsetsOf(context).bottom)
                .clamp(0, constraints.maxHeight),
        child: LedgerScroll(
          children: [
            PageHeading(
              title: strings.search,
              eyebrow: strings.previewData,
              onBack: context.pop,
            ),
            Semantics(
              label: strings.searchHint,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: colors.surface,
                  borderRadius: LedgerSpace.tile,
                  border: Border.all(color: colors.line),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(LedgerSpace.md),
                  child: Row(
                    children: [
                      GlyphIcon(Glyphs.search, size: 20, color: colors.muted),
                      const SizedBox(width: LedgerSpace.sm),
                      Expanded(
                        child: ValueListenableBuilder<TextEditingValue>(
                          valueListenable: _controller,
                          builder: (context, value, child) => Stack(
                            children: [
                              if (value.text.isEmpty)
                                IgnorePointer(
                                  child: Text(
                                    strings.searchHint,
                                    style: LedgerType.body(colors.muted),
                                  ),
                                ),
                              child!,
                            ],
                          ),
                          child: EditableText(
                            controller: _controller,
                            focusNode: _focus,
                            autofocus: true,
                            style: LedgerType.body(colors.ink),
                            cursorColor: colors.accent,
                            backgroundCursorColor: colors.line,
                            textInputAction: TextInputAction.search,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: LedgerSpace.md),
            ValueListenableBuilder<TextEditingValue>(
              valueListenable: _controller,
              builder: (context, value, _) {
                final query = value.text.trim().toLowerCase();
                final results = SampleEntry.values.where(
                  (entry) =>
                      entry.label(strings).toLowerCase().contains(query) ||
                      entry.category
                          .label(strings)
                          .toLowerCase()
                          .contains(query),
                );
                if (results.isEmpty) {
                  return Text(
                    strings.noResults,
                    style: LedgerType.body(colors.muted),
                  );
                }
                return EntryRows(entries: results);
              },
            ),
          ],
        ),
      ),
    );
  }
}
