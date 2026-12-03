import 'dart:math' as math;

import 'package:accounting/design_system/glass/ledger_dock.dart';
import 'package:accounting/design_system/components.dart';
import 'package:accounting/design_system/tokens.dart';
import 'package:accounting/features/prototype/sample_ledger.dart';
import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

class InsightsPage extends StatefulWidget {
  const InsightsPage({super.key});

  @override
  State<InsightsPage> createState() => _InsightsPageState();
}

class _InsightsPageState extends State<InsightsPage> {
  static const monthSpending = [102540, 126400, 147066, 19830];

  bool _monthly = false;
  int _selected = 4;

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final colors = context.tones;
    final values = _monthly ? monthSpending : SampleLedger.weekSpending;
    final labels = _monthly
        ? ['1–7', '8–14', '15–21', '22–27']
        : [
            strings.mon,
            strings.tue,
            strings.wed,
            strings.thu,
            strings.fri,
            strings.sat,
            strings.sun,
          ];
    final total = values.reduce((a, b) => a + b);
    return LedgerScroll(
      bottomSpace: LedgerDock.contentInset(context),
      collapsible: true,
      heading: PageHeading(
        title: strings.statistics,
        eyebrow: strings.previewData,
      ),
      children: [
        LedgerSegments<bool>(
          values: [(false, strings.week), (true, strings.thisMonth)],
          value: _monthly,
          onChanged: (value) => setState(() {
            _monthly = value;
            _selected = value ? monthSpending.length - 1 : 4;
          }),
        ),
        const SizedBox(height: LedgerSpace.sm),
        SectionHeading(strings.trend),
        DecoratedBox(
          decoration: BoxDecoration(
            color: colors.surface,
            borderRadius: LedgerSpace.panel,
            border: Border.all(color: colors.line),
          ),
          child: Padding(
            padding: const EdgeInsets.all(LedgerSpace.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(strings.expense, style: LedgerType.label(colors.muted)),
                const SizedBox(height: LedgerSpace.xxs),
                Text(
                  SampleLedger.money(strings, total),
                  style: LedgerType.amount(
                    colors.ink,
                    size: 33,
                    emphasized: true,
                  ),
                ),
                const SizedBox(height: LedgerSpace.md),
                _SpendingBars(
                  values: values,
                  labels: labels,
                  selected: _selected,
                  onSelect: (index) => setState(() => _selected = index),
                ),
                const SizedBox(height: LedgerSpace.md),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Flexible(
                      child: Text(
                        _monthly ? labels[_selected] : strings.selectedDay,
                        style: LedgerType.label(colors.muted),
                      ),
                    ),
                    Flexible(
                      child: Text(
                        SampleLedger.money(strings, values[_selected]),
                        style: LedgerType.amount(colors.ink),
                      ),
                    ),
                  ],
                ),
                if (!_monthly && values[_selected] > 0) ...[
                  const SizedBox(height: LedgerSpace.sm),
                  LedgerButton(
                    label: strings.records,
                    onPressed: () =>
                        context.push('/activity/${23 + _selected}'),
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: LedgerSpace.sm),
        SectionHeading(strings.categoryBreakdown),
        if (_monthly) ...[
          _CategoryBar(strings.rent, 220000, total),
          _CategoryBar(strings.food, 80236, total),
          _CategoryBar(strings.shopping, 50200, total),
          _CategoryBar(strings.transport, 24300, total),
          _CategoryBar(strings.other, 21100, total),
        ] else ...[
          _CategoryBar(strings.shopping, 12680, total),
          _CategoryBar(strings.food, 6650, total),
          _CategoryBar(strings.transport, 500, total),
        ],
      ],
    );
  }
}

class _SpendingBars extends StatelessWidget {
  const _SpendingBars({
    required this.values,
    required this.labels,
    required this.selected,
    required this.onSelect,
  });

  final List<int> values;
  final List<String> labels;
  final int selected;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final colors = context.tones;
    final maxValue = values.reduce(math.max);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        for (final (index, cents) in values.indexed)
          Expanded(
            child: Semantics(
              label:
                  '${labels[index]} ${SampleLedger.money(context.strings, cents)}',
              child: prism.PressSurface(
                fill: const Color(0x00000000),
                shape: prism.AppShape.full,
                selected: index == selected,
                onPressed: () => onSelect(index),
                child: Column(
                  children: [
                    SizedBox(
                      height: 96,
                      child: Align(
                        alignment: Alignment.bottomCenter,
                        child: AnimatedContainer(
                          duration: LedgerMotion.duration(
                            context,
                            LedgerMotion.quick,
                          ),
                          curve: LedgerMotion.enter,
                          height: cents == 0 ? 3 : 8 + 88 * cents / maxValue,
                          width: values.length == 4 ? 34 : 22,
                          decoration: BoxDecoration(
                            borderRadius: const BorderRadius.vertical(
                              top: Radius.circular(5),
                            ),
                            color: index == selected
                                ? colors.accent
                                : cents == 0
                                ? colors.line
                                : colors.highlight,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: LedgerSpace.xs),
                    Text(
                      labels[index],
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: LedgerType.label(colors.muted),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _CategoryBar extends StatelessWidget {
  const _CategoryBar(this.title, this.cents, this.total);

  final String title;
  final int cents;
  final int total;

  @override
  Widget build(BuildContext context) {
    final colors = context.tones;
    final fraction = cents / total;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: LedgerSpace.xs),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(child: Text(title, style: LedgerType.body(colors.ink))),
              Text(
                NumberFormat.percentPattern(context.strings.localeName)
                    .format(fraction),
                style: LedgerType.label(colors.muted),
              ),
              const SizedBox(width: LedgerSpace.md),
              Text(
                SampleLedger.money(context.strings, cents),
                style: LedgerType.amount(colors.ink),
              ),
            ],
          ),
          const SizedBox(height: LedgerSpace.xs),
          ClipRRect(
            borderRadius: LedgerSpace.pill,
            child: ColoredBox(
              color: colors.line,
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: FractionallySizedBox(
                  widthFactor: fraction,
                  child: SizedBox(
                    height: 4,
                    child: ColoredBox(color: colors.accent),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
