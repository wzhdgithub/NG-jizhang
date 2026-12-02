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
  static const _maxY = 1.12;
  int? _selected;
  CategoryKind? _flow;
  ({int? index, CategoryKind? flow})? _beforeScrub;
  late var _series = _makeSeries();

  @override
  void didUpdateWidget(covariant ReportTrend oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.points != widget.points ||
        oldWidget.assets != widget.assets) {
      _series = _makeSeries();
    }
    if (oldWidget.points != widget.points) {
      final previous = _selected;
      final next = previous == null
          ? -1
          : widget.points.indexWhere(
              (point) => point.range == oldWidget.points[previous].range,
            );
      _selected = next < 0 ? null : next;
      if (next < 0) _flow = null;
      _beforeScrub = null;
    }
  }

  ({List<List<FlSpot>> lines, double minY, bool show}) _makeSeries() {
    final lines = widget.assets
        ? [widget.points.map((item) => item.netAssets)]
        : [
            widget.points.map((item) => item.flow.income),
            widget.points.map((item) => item.flow.expense),
          ];
    final values = lines.expand((line) => line);
    final max = values.fold(
      BigInt.one,
      (max, value) => value.abs() > max ? value.abs() : max,
    );
    return (
      lines: [
        for (final series in lines)
          [
            for (final (position, value) in series.indexed)
              FlSpot(position.toDouble(), _visualRatio(value, max)),
          ],
      ],
      minY: values.any((value) => value.isNegative) ? -1.08 : 0,
      show: values.any((value) => value != BigInt.zero),
    );
  }

  void _selectAt(Offset at, Size size) {
    if (size.isEmpty) return;
    final index = (at.dx / size.width * (widget.points.length - 1))
        .round()
        .clamp(0, widget.points.length - 1);
    final value = _maxY - (at.dy / size.height) * (_maxY - _series.minY);
    final lines = _series.lines;
    final flow = widget.assets
        ? null
        : (lines[0][index].y - value).abs() <= (lines[1][index].y - value).abs()
        ? CategoryKind.income
        : CategoryKind.expense;
    if (index == _selected && flow == _flow) return;
    setState(() {
      _selected = index;
      _flow = flow;
    });
  }

  void _cancelScrub() {
    final before = _beforeScrub;
    if (before == null) return;
    setState(() {
      _selected = before.index;
      _flow = before.flow;
      _beforeScrub = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    if (AmountPrivacy.hides(context)) return Text(strings.hiddenChart);
    if (widget.points.isEmpty) return Text(strings.reportEmptyChart);
    final colors = context.tones;
    final selection = _selected ?? widget.points.length - 1;
    final point = widget.points[selection];
    final show = _series.show;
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
              child: LayoutBuilder(
                builder: (context, constraints) {
                  void select(Offset at) => _selectAt(at, constraints.biggest);
                  return Listener(
                    // An accepted Flutter drag can route a pointer cancellation
                    // to onDragEnd. Restore the selection before it reaches that recognizer.
                    onPointerCancel: (_) => _cancelScrub(),
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTapUp: (event) {
                        select(event.localPosition);
                        LedgerMotion.haptic(context);
                      },
                      onHorizontalDragStart: (event) {
                        _beforeScrub = (index: _selected, flow: _flow);
                        select(event.localPosition);
                      },
                      onHorizontalDragUpdate: (event) =>
                          select(event.localPosition),
                      onHorizontalDragEnd: (_) {
                        if (_beforeScrub != null) {
                          setState(() => _beforeScrub = null);
                        }
                      },
                      onHorizontalDragCancel: _cancelScrub,
                      child: _ReportPlot<LineChartData>(
                        data: LineChartData(
                          minX: widget.points.length == 1 ? -1 : 0,
                          maxX: widget.points.length == 1
                              ? 1
                              : (widget.points.length - 1).toDouble(),
                          minY: _series.minY,
                          maxY: _maxY,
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
                            for (final (index, spots) in _series.lines.indexed)
                              LineChartBarData(
                                spots: spots,
                                color: index == 0 ? colors.accent : colors.warm,
                                dashArray: index == 0 ? null : const [5, 3],
                                barWidth:
                                    _flow != null &&
                                        ((_flow == CategoryKind.income) ==
                                            (index == 0))
                                    ? 3.25
                                    : 2.5,
                                dotData: FlDotData(
                                  checkToShowDot: (spot, _) =>
                                      spot.x == selection,
                                ),
                              ),
                          ],
                          lineTouchData: const LineTouchData(enabled: false),
                        ),
                        seed: (data) => data.copyWith(
                          lineBarsData: [
                            for (final bar in data.lineBarsData)
                              bar.copyWith(
                                spots: [
                                  for (final spot in bar.spots)
                                    FlSpot(spot.x, 0),
                                ],
                              ),
                          ],
                        ),
                        direct: _beforeScrub != null,
                        buildChart: (data, duration) => LineChart(
                          data,
                          duration: duration,
                          curve: LedgerMotion.enter,
                        ),
                      ),
                    ),
                  );
                },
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
          DetailValue(
            strings.reportCloseValue,
            amount(point.netAssets),
            animateValue: _beforeScrub == null,
          )
        else ...[
          _TrendValue(
            label: strings.income,
            amount: amount(point.flow.income),
            color: show ? colors.accent : null,
            animate: _beforeScrub == null,
          ),
          _TrendValue(
            label: strings.expense,
            amount: amount(point.flow.expense),
            color: show ? colors.warm : null,
            animate: _beforeScrub == null,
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
              animateLabel: _beforeScrub == null,
              glyph: LedgerGlyphs.calendar,
              onPressed: widget.points.length == 1
                  ? null
                  : () async {
                      final range = await selectLedgerOption(
                        context,
                        strings.reportRange,
                        [
                          for (final point in widget.points)
                            (point.range, insightRangeLabel(point.range)),
                        ],
                      );
                      if (!mounted || range == null) return;
                      final index = widget.points.indexWhere(
                        (point) => point.range == range,
                      );
                      if (index >= 0) {
                        setState(() {
                          _selected = index;
                          _flow = null;
                        });
                      }
                    },
            ),
            LedgerButton(
              label: drillLabel,
              animateLabel: _beforeScrub == null,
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
    required this.animate,
    this.dashed = false,
  });

  final String label;
  final String amount;
  final Color? color;
  final bool dashed;
  final bool animate;

  @override
  Widget build(BuildContext context) {
    final value = DetailValue(label, amount, animateValue: animate);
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

typedef ReportSlice = ({
  (String, String) id,
  String label,
  BigInt minor,
  VoidCallback onDrill,
});

class ReportShares extends StatefulWidget {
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
  State<ReportShares> createState() => _ReportSharesState();
}

class _ReportSharesState extends State<ReportShares> {
  (String, String)? _pressed;

  void _press((String, String)? value) {
    if (_pressed != value) setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    if (AmountPrivacy.hides(context)) return Text(strings.hiddenChart);
    final colors = context.tones;
    final positive = widget.slices
        .where((row) => row.minor > BigInt.zero)
        .toList();
    final total = positive.fold(BigInt.zero, (sum, row) => sum + row.minor);
    final palette = [colors.accent, colors.warm, colors.positive, colors.muted];
    final segmentColors = {
      for (final (index, item) in positive.indexed)
        item.id: palette[index % palette.length],
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeading(widget.title),
        if (positive.isNotEmpty) ...[
          Text(widget.chartLabel, style: LedgerType.label(colors.muted)),
          SizedBox(
            height: 156,
            child: _ReportPlot<PieChartData>(
              data: PieChartData(
                centerSpaceRadius: 42,
                sectionsSpace: 2,
                sections: [
                  for (final item in positive)
                    PieChartSectionData(
                      value: _visualRatio(item.minor, total),
                      color: segmentColors[item.id]!,
                      radius:
                          item.id == _pressed && LedgerMotion.enabled(context)
                          ? 27
                          : 22,
                      showTitle: false,
                    ),
                ],
                pieTouchData: PieTouchData(
                  touchCallback: (event, response) {
                    final index =
                        response?.touchedSection?.touchedSectionIndex ?? -1;
                    final item = index >= 0 && index < positive.length
                        ? positive[index]
                        : null;
                    if (event is FlTapDownEvent) {
                      _press(item?.id);
                    } else if (event is FlTapCancelEvent) {
                      _press(null);
                    } else if (event is FlTapUpEvent) {
                      final pressed = _pressed;
                      _press(null);
                      if (item != null &&
                          (pressed == null || pressed == item.id)) {
                        LedgerMotion.haptic(context);
                        item.onDrill();
                      }
                    }
                  },
                ),
              ),
              seed: (data) => data.copyWith(
                startDegreeOffset: -16,
                sections: [
                  for (final section in data.sections)
                    section.copyWith(radius: 7),
                ],
              ),
              buildChart: (data, duration) =>
                  PieChart(data, duration: duration, curve: LedgerMotion.enter),
            ),
          ),
        ],
        if (widget.slices.isEmpty)
          Text(strings.reportEmptyChart, style: LedgerType.label(colors.muted)),
        for (final row in widget.slices) ...[
          LedgerOption(
            key: ValueKey(row.id),
            title: row.label,
            subtitle: row.minor <= BigInt.zero
                ? null
                : formatPercent(
                    roundRatio(row.minor * BigInt.from(10000), total),
                    showSign: false,
                  ),
            glyph: LedgerGlyphs.chart,
            iconColor: segmentColors[row.id] ?? colors.muted,
            trailing: Flexible(
              child: Align(
                alignment: AlignmentDirectional.centerEnd,
                child: LedgerMotionAmount(
                  visibleLedgerMoney(
                    context,
                    widget.currency,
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

class _ReportPlot<T extends BaseChartData> extends StatefulWidget {
  const _ReportPlot({
    required this.data,
    required this.seed,
    required this.buildChart,
    this.direct = false,
  });

  final T data;
  final T Function(T) seed;
  final Widget Function(T, Duration) buildChart;
  final bool direct;

  @override
  State<_ReportPlot<T>> createState() => _ReportPlotState<T>();
}

class _ReportPlotState<T extends BaseChartData> extends State<_ReportPlot<T>> {
  var _ready = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() => _ready = true);
    });
  }

  @override
  Widget build(BuildContext context) {
    final duration = widget.direct
        ? Duration.zero
        : LedgerMotion.duration(context, LedgerMotion.emphasized);
    return RepaintBoundary(
      child: widget.buildChart(
        _ready || duration == Duration.zero
            ? widget.data
            : widget.seed(widget.data),
        duration,
      ),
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
