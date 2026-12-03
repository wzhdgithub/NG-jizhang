import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:accounting/design_system/appearance_controls.dart';
import 'package:accounting/design_system/components.dart';
import 'package:accounting/design_system/glass/ledger_dock.dart';
import 'package:accounting/design_system/glass/ledger_glass.dart';
import 'package:accounting/design_system/tokens.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';
import 'package:prism_ui/slider.dart' as prism_controls;
import 'package:prism_ui/prism_ui.dart' as prism;

class GlassPlaygroundPage extends StatefulWidget {
  const GlassPlaygroundPage({super.key});

  @override
  State<GlassPlaygroundPage> createState() => _GlassPlaygroundPageState();
}

class _GlassPlaygroundPageState extends State<GlassPlaygroundPage>
    with SingleTickerProviderStateMixin {
  final _timings = <ui.FrameTiming>[];
  late final _motion = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 2),
  );
  Timer? _measurement;
  bool _collecting = false;
  bool _previewGlass = false;
  _Sample? _sample;
  double _blur = 3;
  double _refraction = 56;
  double _rim = .42;
  int _previewWidth = 0;
  int _selected = 0;

  void _collect(List<ui.FrameTiming> timings) => _timings.addAll(timings);

  // Let the measurement button and any scroll indicator settle before sampling.
  void _measure() {
    final budget = 1000000 / View.of(context).display.refreshRate;
    final mode = _previewGlass ? 'glass' : 'solid';
    final animated = _motion.isAnimating;
    setState(() {
      _sample = null;
      _measurement = Timer(const Duration(seconds: 1), () {
        _timings.clear();
        _collecting = true;
        SchedulerBinding.instance.addTimingsCallback(_collect);
        _measurement = Timer(const Duration(seconds: 6), () {
          _stopCollecting();
          final result = _Sample.from(_timings, budget);
          debugPrint(
            'LedgerProfile mode=$mode animated=$animated frames=${result.frames} '
            'budgetMs=${(budget / 1000).toStringAsFixed(2)} buildP95=${result.buildP95} '
            'rasterP95=${result.rasterP95} overBudget=${result.overBudget}',
          );
          setState(() {
            _measurement = null;
            _sample = result;
          });
        });
      });
    });
  }

  void _stopCollecting() {
    if (!_collecting) return;
    SchedulerBinding.instance.removeTimingsCallback(_collect);
    _collecting = false;
  }

  @override
  void dispose() {
    _measurement?.cancel();
    _stopCollecting();
    _motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.tones;
    final strings = context.strings;
    final rate = View.of(context).display.refreshRate;
    final canAnimate = LedgerMotion.enabled(context);
    if (!canAnimate && _motion.isAnimating) _motion.stop();
    return LedgerScroll(
      heading: PageHeading(
        title: strings.playground,
        onBack: context.canPop() ? context.pop : null,
      ),
      children: [
        GlassScene(
          child: Builder(
            builder: (context) {
              final glass = prism.LiquidGlassScope.of(context);
              _previewGlass = glass;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: switch (_previewWidth) {
                          1 => 380,
                          2 => 308,
                          _ => double.infinity,
                        },
                      ),
                      child: SizedBox(
                        height: 242,
                        child: ClipRRect(
                          borderRadius: LedgerSpace.panel,
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              RepaintBoundary(
                                child: CustomPaint(
                                  painter: _BackdropPainter(
                                    motion: _motion,
                                    base: colors.balance,
                                    green: colors.accent,
                                    warm: const Color(0xFFDEAA74),
                                    cream: const Color(0xFFD9E8CF),
                                  ),
                                ),
                              ),
                              Center(
                                child: Padding(
                                  padding: const EdgeInsets.only(bottom: 36),
                                  child: glass
                                      ? prism.LiquidGlass(
                                          style: prism.LiquidGlassStyle(
                                            tint: colors.surface.withValues(
                                              alpha: colors.dark ? .48 : .25,
                                            ),
                                            blur: _blur,
                                            refraction: _refraction,
                                            rim: _rim,
                                            hairline: .25,
                                          ),
                                          child: const SizedBox(
                                            width: 164,
                                            height: 66,
                                          ),
                                        )
                                      : DecoratedBox(
                                          decoration: BoxDecoration(
                                            color: colors.surface,
                                            borderRadius: LedgerSpace.pill,
                                            border: Border.all(
                                              color: colors.line,
                                            ),
                                          ),
                                          child: const SizedBox(
                                            width: 164,
                                            height: 66,
                                          ),
                                        ),
                                ),
                              ),
                              Positioned(
                                bottom: LedgerSpace.md,
                                left: LedgerSpace.sm,
                                right: LedgerSpace.sm,
                                child: Center(
                                  child: LedgerDock(
                                    index: _selected,
                                    onSelected: (index) =>
                                        setState(() => _selected = index),
                                    onEntry: () =>
                                        context.push('/entry-preview'),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: LedgerSpace.xs),
                  Text(
                    '${glass ? strings.glassRendering : strings.glassSolid} · ${rate.toStringAsFixed(0)} Hz',
                    style: LedgerType.label(colors.muted),
                  ),
                  if (!ui.ImageFilter.isShaderFilterSupported)
                    Text(
                      strings.shaderUnavailable,
                      style: LedgerType.label(colors.muted),
                    ),
                ],
              );
            },
          ),
        ),
        const SizedBox(height: LedgerSpace.md),
        LedgerSegments<int>(
          values: [
            (0, strings.fullSize),
            (1, strings.phone),
            (2, strings.compact),
          ],
          value: _previewWidth,
          onChanged: (value) => setState(() => _previewWidth = value),
        ),
        const SizedBox(height: LedgerSpace.sm),
        Wrap(
          spacing: LedgerSpace.xs,
          runSpacing: LedgerSpace.xs,
          children: [
            LedgerButton(
              label: _motion.isAnimating
                  ? strings.pauseBackground
                  : strings.animateBackground,
              onPressed: !canAnimate || _measurement != null
                  ? null
                  : () => setState(() {
                      if (_motion.isAnimating) {
                        _motion.stop();
                      } else {
                        _motion.repeat(
                          reverse: true,
                          period: LedgerMotion.duration(
                            context,
                            const Duration(seconds: 2),
                          ),
                        );
                      }
                    }),
            ),
            LedgerButton(
              label: _measurement == null
                  ? strings.sampleFrames
                  : strings.sampling,
              onPressed: _measurement == null ? _measure : null,
            ),
          ],
        ),
        if (_sample case final result?) ...[
          DetailValue(strings.frameSummary, '${result.frames}'),
          DetailValue(strings.frameBudget, '${result.budget} ms'),
          if (result.frames > 0) ...[
            DetailValue(strings.buildP95, '${result.buildP95} ms'),
            DetailValue(strings.rasterP95, '${result.rasterP95} ms'),
            DetailValue(strings.overBudget, '${result.overBudget}'),
          ],
        ],
        const SizedBox(height: LedgerSpace.md),
        _TuningSlider(
          label: strings.refraction,
          value: _refraction,
          max: 95,
          onChanged: (value) => setState(() => _refraction = value),
        ),
        _TuningSlider(
          label: strings.blur,
          value: _blur,
          max: 16,
          onChanged: (value) => setState(() => _blur = value),
        ),
        _TuningSlider(
          label: strings.rim,
          value: _rim,
          max: 1,
          onChanged: (value) => setState(() => _rim = value),
        ),
        const SizedBox(height: LedgerSpace.md),
        SectionHeading(strings.appearance),
        const AppearanceControls(),
        const SizedBox(height: LedgerSpace.md),
        LedgerButton(
          label: strings.opticsProbe,
          onPressed: () => context.push('/glass-check'),
        ),
      ],
    );
  }
}

class _TuningSlider extends StatelessWidget {
  const _TuningSlider({
    required this.label,
    required this.value,
    required this.max,
    required this.onChanged,
  });

  final String label;
  final double value;
  final double max;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        children: [
          Expanded(
            child: Text(label, style: LedgerType.label(context.tones.ink)),
          ),
          Text(
            value.toStringAsFixed(max == 1 ? 2 : 0),
            style: LedgerType.amount(context.tones.muted, size: 13),
          ),
        ],
      ),
      Semantics(
        label: label,
        child: prism_controls.Slider(
          value: value,
          min: 0,
          max: max,
          onChanged: onChanged,
        ),
      ),
    ],
  );
}

class _BackdropPainter extends CustomPainter {
  _BackdropPainter({
    required this.motion,
    required this.base,
    required this.green,
    required this.warm,
    required this.cream,
  }) : super(repaint: motion);

  final Animation<double> motion;
  final Color base;
  final Color green;
  final Color warm;
  final Color cream;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint();
    canvas.drawRect(Offset.zero & size, paint..color = base);
    final dx = (motion.value - .5) * 70;
    canvas.drawCircle(
      Offset(size.width * .32 + dx, 119),
      77,
      paint..color = green,
    );
    canvas.drawRect(
      Rect.fromLTWH(size.width * .64 - dx, 0, size.width * .17, size.height),
      paint..color = warm,
    );
    for (var y = 21.0; y < size.height; y += 23) {
      canvas.drawLine(
        Offset(0, y),
        Offset(size.width, y),
        paint
          ..color = cream.withValues(alpha: .42)
          ..strokeWidth = 1,
      );
    }
    canvas.drawCircle(
      Offset(size.width * .49 + dx, 110),
      17,
      paint..color = cream,
    );
  }

  @override
  bool shouldRepaint(_BackdropPainter oldDelegate) =>
      base != oldDelegate.base ||
      green != oldDelegate.green ||
      warm != oldDelegate.warm ||
      cream != oldDelegate.cream;
}

class _Sample {
  const _Sample({
    required this.frames,
    required this.budget,
    required this.buildP95,
    required this.rasterP95,
    required this.overBudget,
  });
  final int frames;
  final String budget;
  final String buildP95;
  final String rasterP95;
  final int overBudget;

  factory _Sample.from(List<ui.FrameTiming> frames, double budget) {
    String percentile(List<int> values) {
      if (values.isEmpty) return '—';
      values.sort();
      final value = values[math.max(0, (values.length * .95).ceil() - 1)];
      return (value / 1000).toStringAsFixed(2);
    }

    return _Sample(
      frames: frames.length,
      budget: (budget / 1000).toStringAsFixed(2),
      buildP95: percentile(
        frames.map((frame) => frame.buildDuration.inMicroseconds).toList(),
      ),
      rasterP95: percentile(
        frames.map((frame) => frame.rasterDuration.inMicroseconds).toList(),
      ),
      overBudget: frames
          .where(
            (frame) =>
                frame.buildDuration.inMicroseconds > budget ||
                frame.rasterDuration.inMicroseconds > budget,
          )
          .length,
    );
  }
}
