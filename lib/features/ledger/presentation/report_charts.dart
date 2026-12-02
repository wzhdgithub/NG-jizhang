import 'package:accounting/core/money/money.dart';
import 'package:accounting/design_system/components.dart';
import 'package:accounting/design_system/ledger_dialog.dart';
import 'package:accounting/design_system/ledger_glyphs.dart';
import 'package:accounting/design_system/tokens.dart';
import 'package:accounting/features/ledger/domain/insight_models.dart';
import 'package:accounting/features/ledger/domain/ledger.dart';
import 'package:accounting/features/ledger/presentation/budget_page.dart';
import 'package:accounting/features/ledger/presentation/ledger_format.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/widgets.dart';
import 'package:accounting/features/security/presentation/privacy_scope.dart';

class ReportTrend extends StatefulWidget {
  const ReportTrend({
    super.key,
    required this.currency,
    required this.points,
    required this.onDrill,
    this.assets = false,
  });
  final Currency currency;
  final List<TrendPoint> points;
  final void Function(TrendPoint point, CategoryKind? flow) onDrill;
  final bool assets;

  @override
  State<ReportTrend> createState() => _ReportTrendState();
}

class _ReportTrendState extends State<ReportTrend> {
  int? _selected;
  CategoryKind? _flow;

  @override
  void didUpdateWidget(covariant ReportTrend oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.points != widget.points) {
      _selected = null;
      _flow = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    if (AmountPrivacy.hides(context)) return Text(strings.hiddenChart);
    final colors = context.tones;
    final lines = widget.assets
        ? [widget.points.map((item) => item.netAssets).toList()]
        : [
            widget.points.map((item) => item.flow.income).toList(),
            widget.points.map((item) => item.flow.expense).toList(),
          ];
    final values = lines.expand((value) => value);
    final max = values.fold(
      BigInt.one,
      (max, value) => value.abs() > max ? value.abs() : max,
    );
    final negative = values.any((value) => value.isNegative);
    final selection = _selected ?? widget.points.length - 1;
    final point = widget.points[selection];
    final show =
        max > BigInt.one || values.any((value) => value != BigInt.zero);
    String amount(BigInt minor) =>
        visibleLedgerMoney(context, widget.currency, minor, strings.localeName);
    final drillLabel = switch (_flow) {
      CategoryKind.income => '${strings.reportSegment} · ${strings.income}',
      CategoryKind.expense => '${strings.reportSegment} · ${strings.expense}',
      null => strings.reportSegment,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeading(
          widget.assets ? strings.reportNetTrend : strings.reportFlow,
        ),
        if (widget.assets)
          Text(strings.reportNetBasis, style: LedgerType.label(colors.muted)),
        if (show)
          SizedBox(
            height: 154,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 14, 12, 8),
              child: LineChart(
                LineChartData(
                  minX: widget.points.length == 1 ? -1 : 0,
                  maxX: widget.points.length == 1
                      ? 1
                      : (widget.points.length - 1).toDouble(),
                  minY: negative ? -1.08 : 0,
                  maxY: 1.12,
                  titlesData: const FlTitlesData(show: false),
                  borderData: FlBorderData(show: false),
                  gridData: FlGridData(
                    drawVerticalLine: false,
                    horizontalInterval: .5,
                    getDrawingHorizontalLine: (_) =>
                        FlLine(color: colors.line, strokeWidth: 1),
                  ),
                  extraLinesData: ExtraLinesData(
                    extraLinesOnTop: false,
                    verticalLines: [
                      VerticalLine(
                        x: selection.toDouble(),
                        color: colors.muted,
                        strokeWidth: 1,
                      ),
                    ],
                  ),
                  lineBarsData: [
                    for (final (index, series) in lines.indexed)
                      LineChartBarData(
                        spots: [
                          for (final (position, value) in series.indexed)
                            FlSpot(
                              position.toDouble(),
                              _visualRatio(value, max),
                            ),
                        ],
                        color: index == 0 ? colors.accent : colors.warm,
                        dashArray: index == 0 ? null : const [5, 3],
                        barWidth: 2.5,
                        dotData: FlDotData(
                          checkToShowDot: (spot, _) => spot.x == selection,
                        ),
                      ),
                  ],
                  lineTouchData: LineTouchData(
                    handleBuiltInTouches: false,
                    touchCallback: (event, response) {
                      if (event is! FlTapUpEvent) return;
                      final spot = response?.lineBarSpots?.firstOrNull;
                      if (spot == null) return;
                      setState(() {
                        _selected = spot.spotIndex;
                        _flow = widget.assets
                            ? null
                            : (spot.barIndex == 0
                                  ? CategoryKind.income
                                  : CategoryKind.expense);
                      });
                    },
                  ),
                ),
                duration: LedgerMotion.duration(context, LedgerMotion.fast),
              ),
            ),
          )
        else
          Padding(
            padding: const EdgeInsets.symmetric(vertical: LedgerSpace.sm),
            child: Text(
              strings.reportEmptyChart,
              style: LedgerType.label(colors.muted),
            ),
          ),
        if (widget.assets)
          DetailValue(strings.reportCloseValue, amount(point.netAssets))
        else ...[
          _TrendValue(
            label: strings.income,
            amount: amount(point.flow.income),
            color: show ? colors.accent : null,
          ),
          _TrendValue(
            label: strings.expense,
            amount: amount(point.flow.expense),
            color: show ? colors.warm : null,
            dashed: true,
          ),
        ],
        const SizedBox(height: LedgerSpace.xs),
        Wrap(
          spacing: LedgerSpace.xs,
          runSpacing: LedgerSpace.xs,
          children: [
            LedgerButton(
              label: insightRangeLabel(point.range),
              glyph: LedgerGlyphs.calendar,
              onPressed: widget.points.length == 1
                  ? null
                  : () async {
                      final index = await selectLedgerOption(
                        context,
                        strings.reportRange,
                        [
                          for (final (index, point) in widget.points.indexed)
                            (index, insightRangeLabel(point.range)),
                        ],
                      );
                      if (mounted && index != null) {
                        setState(() {
                          _selected = index;
                          _flow = null;
                        });
                      }
                    },
            ),
            LedgerButton(
              label: drillLabel,
              onPressed: () => widget.onDrill(point, _flow),
            ),
          ],
        ),
      ],
    );
  }
}

class _TrendValue extends StatelessWidget {
  const _TrendValue({
    required this.label,
    required this.amount,
    required this.color,
    this.dashed = false,
  });

  final String label;
  final String amount;
  final Color? color;
  final bool dashed;

  @override
  Widget build(BuildContext context) {
    final value = DetailValue(label, amount);
    if (color == null) return value;
    Widget mark(double width) => ColoredBox(
      color: color!,
      child: SizedBox(width: width, height: 2),
    );
    return Row(
      children: [
        if (dashed) ...[
          mark(6),
          const SizedBox(width: 3),
          mark(6),
        ] else
          mark(15),
        const SizedBox(width: LedgerSpace.xs),
        Expanded(child: value),
      ],
    );
  }
}

typedef ReportSlice = ({String label, BigInt minor, VoidCallback onDrill});

class ReportShares extends StatelessWidget {
  const ReportShares({
    super.key,
    required this.title,
    required this.chartLabel,
    required this.currency,
    required this.slices,
  });
  final String title;
  final String chartLabel;
  final Currency currency;
  final List<ReportSlice> slices;

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    if (AmountPrivacy.hides(context)) return Text(strings.hiddenChart);
    final colors = context.tones;
    final positive = slices.where((row) => row.minor > BigInt.zero).toList();
    final total = positive.fold(BigInt.zero, (sum, row) => sum + row.minor);
    final palette = [colors.accent, colors.warm, colors.positive, colors.muted];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeading(title),
        if (positive.isNotEmpty) ...[
          Text(chartLabel, style: LedgerType.label(colors.muted)),
          SizedBox(
            height: 156,
            child: PieChart(
              PieChartData(
                centerSpaceRadius: 42,
                sectionsSpace: 2,
                sections: [
                  for (final (index, item) in positive.indexed)
                    PieChartSectionData(
                      value: _visualRatio(item.minor, total),
                      color: palette[index % palette.length],
                      radius: 22,
                      showTitle: false,
                    ),
                ],
                pieTouchData: PieTouchData(
                  touchCallback: (event, response) {
                    if (event is! FlTapUpEvent) return;
                    final index =
                        response?.touchedSection?.touchedSectionIndex ?? -1;
                    if (index >= 0 && index < positive.length) {
                      positive[index].onDrill();
                    }
                  },
                ),
              ),
              duration: LedgerMotion.duration(context, LedgerMotion.fast),
            ),
          ),
        ],
        if (slices.isEmpty)
          Text(strings.reportEmptyChart, style: LedgerType.label(colors.muted)),
        for (final (index, row) in slices.indexed) ...[
          LedgerOption(
            title: row.label,
            subtitle: row.minor <= BigInt.zero
                ? null
                : formatPercent(
                    roundRatio(row.minor * BigInt.from(10000), total),
                    showSign: false,
                  ),
            glyph: LedgerGlyphs.chart,
            iconColor: row.minor > BigInt.zero
                ? palette[index % palette.length]
                : colors.muted,
            trailing: Flexible(
              child: Align(
                alignment: AlignmentDirectional.centerEnd,
                child: Text(
                  visibleLedgerMoney(
                    context,
                    currency,
                    row.minor,
                    strings.localeName,
                  ),
                  style: LedgerType.amount(colors.ink),
                  textAlign: TextAlign.end,
                ),
              ),
            ),
            onPressed: row.onDrill,
          ),
          const LedgerRule(),
        ],
      ],
    );
  }
}

String formatPercent(BigInt points, {bool showSign = true}) {
  final hundred = BigInt.from(100);
  final value = points.abs();
  final sign = points.isNegative
      ? '−'
      : showSign && points > BigInt.zero
      ? '+'
      : '';
  return "$sign${value ~/ hundred}.${(value % hundred).toString().padLeft(2, '0')}%";
}

double _visualRatio(BigInt value, BigInt scale) {
  final scaled = roundRatio(value * BigInt.from(1000000), scale).toInt();
  return (value > BigInt.zero && scaled == 0 ? 1 : scaled) / 1000000;
}
