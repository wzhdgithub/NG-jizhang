import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

abstract final class LedgerMotion {
  static const quick = Duration(milliseconds: 120);
  static const standard = Duration(milliseconds: 220);
  static const emphasized = Duration(milliseconds: 320);
  static const enter = Cubic(.20, .75, .24, 1);
  static const exitCurve = Cubic(.40, 0, .82, .45);

  static final dockSpring = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 510,
    ratio: .84,
  );

  static const pressIn = Duration(milliseconds: 60);
  static const buttonCompression = .024;
  static const keypadCompression = .045;
  static const compactCardStrength = .85;
  static const rowCardStrength = .42;
  static const cardResistance = 44.0;
  static const cardTravelSlop = 1.0;

  static const cardHold = Duration(milliseconds: 260);
  static const cardSpring = SpringDescription(
    mass: 1,
    stiffness: 460,
    damping: 27,
  );
  static const cardPressSpring = SpringDescription(
    mass: 1,
    stiffness: 700,
    damping: 35,
  );
  static const cardFollowSpring = SpringDescription(
    mass: 1,
    stiffness: 4500,
    damping: 125,
  );

  static double scale(BuildContext context) =>
      MediaQuery.maybeDisableAnimationsOf(context) == true
      ? 0
      : context
                .dependOnInheritedWidgetOfExactType<LedgerMotionSettings>()
                ?.scale ??
            1;

  static bool enabled(BuildContext context) => scale(context) > 0;

  static Duration duration(BuildContext context, Duration value) =>
      value * scale(context);

  static void haptic(BuildContext context, {bool confirm = false}) {
    final settings = context
        .getInheritedWidgetOfExactType<LedgerMotionSettings>();
    if (settings?.haptics != true) return;
    unawaited(
      confirm ? HapticFeedback.lightImpact() : HapticFeedback.selectionClick(),
    );
  }
}

class LedgerMotionSettings extends InheritedWidget {
  const LedgerMotionSettings({
    super.key,
    required this.scale,
    required this.haptics,
    required super.child,
  });

  final double scale;
  final bool haptics;

  @override
  bool updateShouldNotify(LedgerMotionSettings oldWidget) =>
      scale != oldWidget.scale || haptics != oldWidget.haptics;
}

/// Passive compression for discrete controls. The child owns activation and
/// competes with scrolling through its native recognizer.
class LedgerPressFeedback extends StatefulWidget {
  const LedgerPressFeedback({
    super.key,
    required this.enabled,
    required this.child,
    this.compression = LedgerMotion.buttonCompression,
  });

  final bool enabled;
  final double compression;
  final Widget child;

  @override
  State<LedgerPressFeedback> createState() => _LedgerPressFeedbackState();
}

class _LedgerPressFeedbackState extends State<LedgerPressFeedback> {
  int? _pointer;
  Offset _down = Offset.zero;

  void _release(int pointer) {
    if (_pointer == pointer) setState(() => _pointer = null);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!LedgerMotion.enabled(context) ||
        !TickerMode.valuesOf(context).enabled) {
      _pointer = null;
    }
  }

  @override
  void didUpdateWidget(LedgerPressFeedback oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.enabled) _pointer = null;
  }

  @override
  Widget build(BuildContext context) {
    final slop = MediaQuery.maybeGestureSettingsOf(context);
    final motion = LedgerMotion.enabled(context);
    return Listener(
      onPointerDown: motion && widget.enabled
          ? (event) {
              if (_pointer != null || event.buttons != kPrimaryButton) return;
              setState(() {
                _pointer = event.pointer;
                _down = event.position;
              });
            }
          : null,
      onPointerMove: (event) {
        if (event.pointer != _pointer) return;
        final limit = computeHitSlop(event.kind, slop);
        if ((event.position - _down).distanceSquared > limit * limit) {
          _release(event.pointer);
        }
      },
      onPointerUp: (event) => _release(event.pointer),
      onPointerCancel: (event) => _release(event.pointer),
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: motion && _pointer != null ? 1 : 0),
        duration: LedgerMotion.duration(
          context,
          _pointer != null ? LedgerMotion.pressIn : LedgerMotion.quick,
        ),
        curve: LedgerMotion.enter,
        builder: (context, depth, child) => Transform.scale(
          scale: 1 - widget.compression * depth,
          transformHitTests: false,
          child: child,
        ),
        child: widget.child,
      ),
    );
  }
}

/// Changes compact, keyed content without animating its hit target.
/// Outgoing visuals are ineligible for focus, input and accessibility.
class LedgerMotionSwap extends StatelessWidget {
  const LedgerMotionSwap({
    super.key,
    required this.child,
    this.offset = const Offset(0, .10),
    this.duration = LedgerMotion.quick,
    this.alignment = Alignment.center,
  });

  final Widget child;
  final Offset offset;
  final Duration duration;
  final AlignmentGeometry alignment;

  @override
  Widget build(BuildContext context) {
    final time = LedgerMotion.duration(context, duration);
    final instant = time == Duration.zero;
    return LayoutBuilder(
      builder: (context, bounds) => AnimatedSwitcher(
        duration: time,
        reverseDuration: time * .75,
        switchInCurve: LedgerMotion.enter,
        switchOutCurve: LedgerMotion.exitCurve.flipped,
        transitionBuilder: (child, position) => SlideTransition(
          position: instant
              ? const AlwaysStoppedAnimation(Offset.zero)
              : position.drive(Tween(begin: offset, end: Offset.zero)),
          transformHitTests: false,
          child: FadeTransition(
            opacity: instant ? const AlwaysStoppedAnimation(1.0) : position,
            child: child,
          ),
        ),
        layoutBuilder: (current, previous) => ClipRect(
          child: Stack(
            alignment: alignment,
            clipBehavior: Clip.none,
            children: [
              if (!instant && previous.isNotEmpty)
                Positioned.fill(
                  child: OverflowBox(
                    alignment: alignment.resolve(Directionality.of(context)),
                    minHeight: 0,
                    maxHeight: bounds.maxHeight,
                    child: ExcludeFocus(
                      child: ExcludeSemantics(
                        child: IgnorePointer(child: previous.last),
                      ),
                    ),
                  ),
                ),
              ?current,
            ],
          ),
        ),
        child: child,
      ),
    );
  }
}

/// Rolls the formatted value as text so intermediate finance values are never
/// fabricated. Use [animate] false for redacted or security-sensitive changes.
class LedgerMotionAmount extends StatelessWidget {
  const LedgerMotionAmount(
    this.text, {
    super.key,
    required this.style,
    this.animate = true,
    this.reverse = false,
    this.textAlign,
  });

  final String text;
  final TextStyle style;
  final bool animate;
  final bool reverse;
  final TextAlign? textAlign;

  @override
  Widget build(BuildContext context) {
    final alignment = switch (textAlign) {
      TextAlign.end || TextAlign.right => AlignmentDirectional.centerEnd,
      TextAlign.center => AlignmentDirectional.center,
      _ => AlignmentDirectional.centerStart,
    };
    final value = FittedBox(
      key: ValueKey(text),
      fit: BoxFit.scaleDown,
      alignment: alignment,
      child: Text(
        text,
        style: style.copyWith(
          fontFeatures: const [
            FontFeature.tabularFigures(),
            FontFeature.liningFigures(),
          ],
        ),
        textAlign: textAlign,
        maxLines: 1,
        softWrap: false,
        textDirection: TextDirection.ltr,
      ),
    );
    if (!animate) return value;
    return LedgerMotionSwap(
      duration: LedgerMotion.quick,
      alignment: alignment,
      offset: Offset(0, reverse ? -.32 : .32),
      child: value,
    );
  }
}
