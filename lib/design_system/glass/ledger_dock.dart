import 'package:accounting/design_system/components.dart';
import 'package:accounting/design_system/ledger_glyphs.dart';
import 'package:accounting/design_system/tokens.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/glyph_icon.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

List<prism.NavigationDockDestination> ledgerDestinations(BuildContext context) {
  final strings = context.strings;
  return [
    prism.NavigationDockDestination(
      glyph: LedgerGlyphs.book,
      label: strings.ledger,
    ),
    prism.NavigationDockDestination(
      glyph: LedgerGlyphs.chart,
      label: strings.statistics,
    ),
    prism.NavigationDockDestination(
      glyph: LedgerGlyphs.wallet,
      label: strings.assets,
    ),
    prism.NavigationDockDestination(
      glyph: LedgerGlyphs.person,
      label: strings.profile,
    ),
  ];
}

class LedgerDock extends StatelessWidget {
  const LedgerDock({
    super.key,
    required this.index,
    required this.onSelected,
    required this.onEntry,
    this.scrolling = false,
  });

  final int index;
  final ValueChanged<int> onSelected;
  final VoidCallback onEntry;
  final bool scrolling;

  static double contentInset(BuildContext context) => heightOf(context) + 26;

  static double heightOf(BuildContext context) =>
      LedgerSpace.dockHeight +
      (2 * (MediaQuery.textScalerOf(context).scale(12) - 12)).clamp(0, 36);

  @override
  Widget build(BuildContext context) {
    final colors = context.tones;
    final destinations = ledgerDestinations(context);
    final glass = prism.LiquidGlassScope.of(context);
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: LedgerSpace.dockMaxWidth),
      child: SizedBox(
        height: heightOf(context),
        child: Row(
          children: [
            Expanded(
              child: RepaintBoundary(
                child: _InteractiveDock(
                  destinations: destinations,
                  index: index,
                  onSelected: onSelected,
                  scrolling: scrolling,
                ),
              ),
            ),
            const SizedBox(width: LedgerSpace.xs),
            Semantics(
              label: context.strings.quickEntry,
              button: true,
              excludeSemantics: true,
              onTap: onEntry,
              child: _EntryControl(
                glass: glass,
                colors: colors,
                onEntry: onEntry,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EntryControl extends StatelessWidget {
  const _EntryControl({
    required this.glass,
    required this.colors,
    required this.onEntry,
  });

  final bool glass;
  final LedgerColors colors;
  final VoidCallback onEntry;

  @override
  Widget build(BuildContext context) {
    void open() {
      LedgerMotion.haptic(context);
      onEntry();
    }

    final control = prism.PressSurface(
      fill: glass ? const Color(0x00000000) : colors.accent,
      shape: prism.AppShape.full,
      onPressed: open,
      child: SizedBox.square(
        dimension: LedgerSpace.dockHeight,
        child: Center(
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: colors.accent,
              shape: BoxShape.circle,
            ),
            child: SizedBox.square(
              dimension: glass ? 40 : 48,
              child: Center(
                child: GlyphIcon(
                  LedgerGlyphs.add,
                  size: 25,
                  color: colors.accentInk,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    final surface = glass
        ? prism.LiquidGlass(style: _dockGlass(colors), child: control)
        : control;
    return prism.ElasticPress(
      enabled: LedgerMotion.scale(context) == 1,
      maxGrowth: 4,
      child: surface,
    );
  }
}

class _InteractiveDock extends StatefulWidget {
  const _InteractiveDock({
    required this.destinations,
    required this.index,
    required this.onSelected,
    required this.scrolling,
  });

  final List<prism.NavigationDockDestination> destinations;
  final bool scrolling;
  final int index;
  final ValueChanged<int> onSelected;

  @override
  State<_InteractiveDock> createState() => _InteractiveDockState();
}

class _InteractiveDockState extends State<_InteractiveDock>
    with TickerProviderStateMixin {
  late final _position = AnimationController.unbounded(
    vsync: this,
    value: widget.index.toDouble(),
  );
  late final _lift = AnimationController(vsync: this);
  int? _preview;

  void _settle(double target, {double velocity = 0}) {
    final scale = LedgerMotion.scale(context);
    if (scale == 0) {
      _position.value = target;
      return;
    }
    final spring = LedgerMotion.dockSpring;
    _position.animateWith(
      SpringSimulation(
        SpringDescription(
          mass: spring.mass,
          stiffness: spring.stiffness / (scale * scale),
          damping: spring.damping / scale,
        ),
        _position.value,
        target,
        velocity.clamp(-6, 6).toDouble(),
        snapToEnd: true,
      ),
    );
  }

  void _engage() {
    final duration = LedgerMotion.duration(context, LedgerMotion.quick);
    if (duration != Duration.zero) {
      _lift.animateTo(1, duration: duration, curve: LedgerMotion.enter);
    }
  }

  void _track(double position) {
    final slot = position.clamp(0.0, widget.destinations.length - 1.0);
    if (LedgerMotion.enabled(context)) _position.value = slot;
    final index = slot.round();
    if (index != (_preview ?? widget.index)) LedgerMotion.haptic(context);
    if (index != _preview) setState(() => _preview = index);
  }

  void _release({required bool commit, double velocity = 0}) {
    final selected = commit ? _preview ?? widget.index : widget.index;
    setState(() => _preview = null);
    final duration = LedgerMotion.duration(context, LedgerMotion.quick);
    if (duration == Duration.zero) {
      _lift.value = 0;
    } else {
      _lift.animateBack(0, duration: duration, curve: LedgerMotion.enter);
    }
    _settle(selected.toDouble(), velocity: velocity);
    if (selected != widget.index) widget.onSelected(selected);
  }

  @override
  void didUpdateWidget(_InteractiveDock oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.index != widget.index && _preview == null) {
      _settle(widget.index.toDouble(), velocity: _position.velocity);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!LedgerMotion.enabled(context)) {
      _position.value = widget.index.toDouble();
      _lift.value = 0;
    }
  }

  @override
  void dispose() {
    _position.dispose();
    _lift.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.tones;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final current = _preview ?? widget.index;
    final count = widget.destinations.length;
    final tabs = Padding(
      padding: const EdgeInsets.all(2),
      child: LayoutBuilder(
        builder: (context, bounds) {
          final slot = bounds.maxWidth / count;
          double indexOf(double x) => (rtl ? count - x / slot : x / slot) - .5;
          return Listener(
            onPointerDown: (_) => _engage(),
            onPointerUp: (_) {
              if (_preview == null) _release(commit: false);
            },
            onPointerCancel: (_) => _release(commit: false),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              excludeFromSemantics: true,
              onHorizontalDragStart: (event) {
                _track(indexOf(event.localPosition.dx));
              },
              onHorizontalDragCancel: () {
                if (_preview != null) _release(commit: false);
              },
              onHorizontalDragUpdate: (event) =>
                  _track(indexOf(event.localPosition.dx)),
              onHorizontalDragEnd: (event) {
                if (_preview == null) return;
                _release(
                  commit: true,
                  velocity:
                      (event.primaryVelocity ?? 0) / slot * (rtl ? -1 : 1),
                );
              },
              child: Stack(
                fit: StackFit.expand,
                children: [
                  AnimatedBuilder(
                    animation: Listenable.merge([_position, _lift]),
                    builder: (context, _) {
                      final index = LedgerMotion.enabled(context)
                          ? _position.value.clamp(0.0, count - 1.0)
                          : current.toDouble();
                      final x = (rtl ? count - 1 - index : index) * slot;
                      final stretch = _lift.value;
                      final idleInset = slot * .11 * (1 - stretch);
                      return Transform.translate(
                        offset: Offset(x, 0),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: Container(
                            width: slot,
                            height: bounds.maxHeight - 10 + stretch * 6,
                            padding: EdgeInsets.symmetric(
                              horizontal: 2 + idleInset,
                            ),
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: Color.alphaBlend(
                                  colors.accent.withValues(
                                    alpha: .13 + stretch * .10,
                                  ),
                                  colors.surface,
                                ),
                                borderRadius: LedgerSpace.pill,
                                border: Border.all(
                                  color: colors.accent.withValues(
                                    alpha: .16 + _lift.value * .16,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                  _tabs(context, colors, current),
                ],
              ),
            ),
          );
        },
      ),
    );
    final surface = prism.LiquidGlassScope.of(context)
        ? prism.LiquidGlass(style: _dockGlass(colors), child: tabs)
        : DecoratedBox(
            decoration: BoxDecoration(
              color: colors.surface,
              borderRadius: LedgerSpace.pill,
              border: Border.all(color: colors.line),
            ),
            child: tabs,
          );
    return TweenAnimationBuilder<double>(
      tween: Tween(
        end: widget.scrolling && LedgerMotion.enabled(context) ? .94 : 1,
      ),
      duration: LedgerMotion.duration(context, LedgerMotion.standard),
      curve: LedgerMotion.enter,
      child: surface,
      builder: (context, scale, child) =>
          Transform.scale(scale: scale, transformHitTests: false, child: child),
    );
  }

  Widget _tabs(BuildContext context, LedgerColors colors, int current) => Row(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final (position, destination) in widget.destinations.indexed)
        Expanded(
          child: prism.PressSurface(
            fill: const Color(0x00000000),
            shape: prism.AppShape.full,
            padding: const EdgeInsets.symmetric(horizontal: 2),
            selected: position == widget.index,
            onPressed: () {
              if (position != widget.index) LedgerMotion.haptic(context);
              widget.onSelected(position);
            },
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                GlyphIcon(
                  destination.glyph,
                  size: 20,
                  color: position == current ? colors.highlightInk : colors.ink,
                ),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    destination.label,
                    maxLines: 1,
                    style: LedgerType.label(
                      position == current ? colors.highlightInk : colors.ink,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
    ],
  );
}

prism.LiquidGlassStyle _dockGlass(LedgerColors colors) =>
    prism.LiquidGlassStyle(
      tint: colors.surface.withValues(alpha: .72),
      blur: 1.5,
      haze: .62,
      hazeBlur: 12,
      refraction: 35,
      bevel: 12,
      saturation: 1.25,
      rim: .34,
      hairline: .32,
    );
