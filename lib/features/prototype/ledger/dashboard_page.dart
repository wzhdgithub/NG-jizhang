import 'package:accounting/design_system/glass/ledger_dock.dart';
import 'package:accounting/design_system/components.dart';
import 'package:accounting/design_system/ledger_glyphs.dart';
import 'package:accounting/design_system/motion_section.dart';
import 'package:accounting/design_system/tokens.dart';
import 'package:accounting/features/prototype/sample_ledger.dart';
import 'package:accounting/features/prototype/ledger/entry_rows.dart';
import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';
import 'package:prism_ui/icons/glyph_icon.dart';
import 'package:prism_ui/icons/glyphs.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

class DashboardPage extends StatefulWidget {
  const DashboardPage({super.key});

  @override
  State<DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends State<DashboardPage> {
  bool _calendar = false;
  int _day = 27;

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    return LedgerScroll(
      bottomSpace: LedgerDock.contentInset(context),
      collapsible: true,
      heading: PageHeading(
        title: strings.bookName,
        eyebrow: strings.previewData,
        action: LedgerIconButton(
          glyph: Glyphs.search,
          label: strings.search,
          onPressed: () => context.push('/search'),
        ),
      ),
      children: [
        const _MonthlyBalance(),
        const SizedBox(height: LedgerSpace.sm),
        const _BudgetShortcut(),
        const SizedBox(height: LedgerSpace.lg),
        LedgerSegments<bool>(
          values: [(false, strings.flow), (true, strings.calendar)],
          value: _calendar,
          onChanged: (value) => setState(() => _calendar = value),
        ),
        const SizedBox(height: LedgerSpace.xs),
        LedgerSection(
          child: _calendar
              ? _MonthCalendar(
                  day: _day,
                  onSelect: (day) => setState(() => _day = day),
                )
              : null,
        ),
        if (_calendar) ...[
          SectionHeading(SampleLedger.day(strings, _day)),
          EntryRows(
            entries: SampleEntry.values.where((entry) => entry.day == _day),
          ),
        ] else ...[
          SectionHeading(strings.today),
          EntryRows(
            entries: SampleEntry.values.where((entry) => entry.day == 27),
          ),
          const SizedBox(height: LedgerSpace.xs),
          SectionHeading(strings.yesterday),
          EntryRows(
            entries: SampleEntry.values.where((entry) => entry.day == 26),
          ),
        ],
      ],
    );
  }
}

class _MonthlyBalance extends StatelessWidget {
  const _MonthlyBalance();

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final colors = context.tones;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.balance,
        borderRadius: LedgerSpace.panel,
      ),
      child: Padding(
        padding: const EdgeInsets.all(LedgerSpace.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Text(
                    strings.netCash,
                    style: LedgerType.body(colors.balanceMuted),
                  ),
                ),
                const SizedBox(width: LedgerSpace.xs),
                DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: LedgerSpace.pill,
                    border: Border.all(
                      color: colors.balanceMuted.withValues(alpha: .36),
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: LedgerSpace.sm,
                      vertical: LedgerSpace.xxs,
                    ),
                    child: Text(
                      strings.month,
                      style: LedgerType.label(colors.balanceInk),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: LedgerSpace.xs),
            Text(
              SampleLedger.money(
                strings,
                SampleLedger.income - SampleLedger.expenses,
              ),
              style: LedgerType.amount(
                colors.balanceInk,
                size: 40,
                emphasized: true,
              ),
            ),
            const SizedBox(height: LedgerSpace.lg),
            ColoredBox(
              color: colors.balanceMuted.withValues(alpha: .26),
              child: const SizedBox(height: 1, width: double.infinity),
            ),
            const SizedBox(height: LedgerSpace.md),
            LayoutBuilder(
              builder: (context, constraints) {
                final wide =
                    constraints.maxWidth >=
                    MediaQuery.textScalerOf(context).scale(230);
                final income = _BalanceMetric(
                  label: strings.income,
                  cents: SampleLedger.income,
                );
                final expense = _BalanceMetric(
                  label: strings.expense,
                  cents: SampleLedger.expenses,
                );
                return wide
                    ? Row(
                        children: [
                          Expanded(child: income),
                          const SizedBox(width: LedgerSpace.xs),
                          Expanded(child: expense),
                        ],
                      )
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          income,
                          const SizedBox(height: LedgerSpace.sm),
                          expense,
                        ],
                      );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _BalanceMetric extends StatelessWidget {
  const _BalanceMetric({required this.label, required this.cents});
  final String label;
  final int cents;

  @override
  Widget build(BuildContext context) {
    final colors = context.tones;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: LedgerType.label(colors.balanceMuted)),
        const SizedBox(height: LedgerSpace.xxs),
        Text(
          SampleLedger.money(context.strings, cents),
          style: LedgerType.amount(colors.balanceInk, size: 18),
        ),
      ],
    );
  }
}

class _BudgetShortcut extends StatelessWidget {
  const _BudgetShortcut();

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final colors = context.tones;
    return prism.PressSurface(
      fill: colors.surface,
      shape: RoundedRectangleBorder(borderRadius: LedgerSpace.tile),
      side: BorderSide(color: colors.line),
      padding: const EdgeInsets.all(LedgerSpace.md),
      onPressed: () => context.push('/budget'),
      child: Row(
        children: [
          SizedBox.square(
            dimension: 42,
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: LedgerSpace.tile,
                color: colors.highlight,
              ),
              child: Center(
                child: GlyphIcon(
                  LedgerGlyphs.chart,
                  size: 21,
                  color: colors.highlightInk,
                ),
              ),
            ),
          ),
          const SizedBox(width: LedgerSpace.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  strings.remainingBudget,
                  style: LedgerType.body(colors.ink),
                ),
                const SizedBox(height: LedgerSpace.xs),
                const BudgetProgress(),
              ],
            ),
          ),
          const SizedBox(width: LedgerSpace.sm),
          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(strings.budgetLeft, style: LedgerType.label(colors.muted)),
                Text(
                  SampleLedger.money(
                    strings,
                    SampleLedger.budget - SampleLedger.expenses,
                  ),
                  style: LedgerType.amount(colors.ink, emphasized: true),
                ),
              ],
            ),
          ),
          const SizedBox(width: LedgerSpace.xxs),
          GlyphIcon(Glyphs.chevronForward, size: 15, color: colors.muted),
        ],
      ),
    );
  }
}

class BudgetProgress extends StatelessWidget {
  const BudgetProgress({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = context.tones;
    const used = SampleLedger.expenses / SampleLedger.budget;
    return Semantics(
      label: context.strings.budgetUsed,
      value: '${(used * 100).round()}%',
      child: ClipRRect(
        borderRadius: LedgerSpace.pill,
        child: ColoredBox(
          color: colors.line,
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: FractionallySizedBox(
              widthFactor: used,
              child: SizedBox(
                height: 5,
                child: ColoredBox(color: colors.accent),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _MonthCalendar extends StatelessWidget {
  const _MonthCalendar({required this.day, required this.onSelect});
  final int day;
  final ValueChanged<int> onSelect;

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
    final start = DateTime(2026, 11).weekday - 1;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeading(strings.month),
        Row(
          children: [
            for (final label in weekdays)
              Expanded(
                child: Text(
                  label,
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  style: LedgerType.label(colors.muted),
                ),
              ),
          ],
        ),
        for (var week = 0; week < 6; week++)
          Row(
            children: [
              for (var column = 0; column < 7; column++)
                Expanded(
                  child: _CalendarDay(
                    value: week * 7 + column + 1 - start,
                    selected: day,
                    onSelect: onSelect,
                  ),
                ),
            ],
          ),
      ],
    );
  }
}

class _CalendarDay extends StatelessWidget {
  const _CalendarDay({
    required this.value,
    required this.selected,
    required this.onSelect,
  });

  final int value;
  final int selected;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    if (value < 1 || value > 30) {
      return const SizedBox(height: LedgerSpace.controlHeight);
    }
    final colors = context.tones;
    final isSelected = value == selected;
    return Semantics(
      label: SampleLedger.day(context.strings, value),
      child: prism.PressSurface(
        fill: isSelected ? colors.accent : const Color(0x00000000),
        shape: prism.AppShape.full,
        minimum: const BoxConstraints(minHeight: LedgerSpace.controlHeight),
        selected: isSelected,
        onPressed: () => onSelect(value),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              '$value',
              style: LedgerType.amount(
                isSelected ? colors.accentInk : colors.ink,
              ),
            ),
            if (SampleEntry.values.any((entry) => entry.day == value))
              SizedBox.square(
                dimension: 4,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: isSelected ? colors.accentInk : colors.accent,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
