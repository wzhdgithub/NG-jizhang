import 'dart:async';
import 'dart:math' as math;

import 'package:accounting/design_system/motion.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

/// A solid card whose touch feedback leaves its layout and child hit targets
/// in place. Child controls keep their own tap, focus and accessibility actions.
class ElasticCard extends StatefulWidget {
  const ElasticCard({
    super.key,
    this.color,
    this.radius = BorderRadius.zero,
    required this.child,
    this.border,
    this.clipContent = false,
    this.strength = 1,
    this.draggable = true,
    this.holdToDrag,
    this.spring = LedgerMotion.cardSpring,
  }) : assert(strength >= 0 && strength <= 1);

  final Color? color;
  final BorderRadius radius;
  final BoxBorder? border;
  final bool clipContent;
  final double strength;
  final bool draggable;
  final SpringDescription spring;

  /// Allows a stationary hold to acquire a two-axis drag. Omit on cards with
  /// their own long-press action. A vertical swipe before this delay scrolls.
  final Duration? holdToDrag;
  final Widget child;

  @override
  State<ElasticCard> createState() => _ElasticCardState();
}

class _ElasticCardState extends State<ElasticCard>
    with SingleTickerProviderStateMixin {
  final _paint = ValueNotifier((press: 0.0, offset: Offset.zero));
  final _shade = ValueNotifier(0.0);
  late final _ticker = createTicker(_tick);
  late final _lifecycle = AppLifecycleListener(
    onStateChange: _lifecycleChanged,
  );
  late final _gesture = _CardGesture(
    canStart: () => _active,
    onDown: () {
      _held = true;
      _startTicker();
    },
    onMove: (delta) {
      final distance = delta.distance;
      _target = distance == 0
          ? Offset.zero
          : delta *
                ((1 - math.exp(-distance / LedgerMotion.cardResistance)) /
                    distance);
      _startTicker();
    },
    onEnd: () {
      _held = false;
      _target = Offset.zero;
      _startTicker();
    },
  );

  final _pressSpring = _SpringStep(LedgerMotion.cardPressSpring);
  final _followSpring = _SpringStep(LedgerMotion.cardFollowSpring);
  late var _returnSpring = _SpringStep(widget.spring);
  var _pressVelocity = 0.0;
  var _velocity = Offset.zero;
  var _target = Offset.zero;
  var _held = false;
  var _tickerMode = true;
  var _foreground = true;
  var _timeScale = 1.0;
  var _elapsed = Duration.zero;
  var _routes = <ModalRoute<dynamic>>{};

  bool get _active =>
      widget.strength > 0 &&
      _timeScale > 0 &&
      _tickerMode &&
      _foreground &&
      _routes.every((route) => route.isCurrent);

  @override
  void initState() {
    super.initState();
    final state = _lifecycle.binding.lifecycleState;
    _foreground = state == null || state == AppLifecycleState.resumed;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _timeScale = LedgerMotion.scale(context);
    _tickerMode = TickerMode.valuesOf(context).enabled;
    final navigator = Navigator.maybeOf(context);
    final routes = {
      ?ModalRoute.of(context),
      // A root route can cover the shell while its branch remains current.
      if (navigator != null) ?ModalRoute.of(navigator.context),
    };
    for (final route in _routes.difference(routes)) {
      route.secondaryAnimation?.removeListener(_checkActive);
    }
    for (final route in routes.difference(_routes)) {
      route.secondaryAnimation?.addListener(_checkActive);
    }
    _routes = routes;
    _checkActive();
  }

  @override
  void didUpdateWidget(ElasticCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.spring != oldWidget.spring) {
      _returnSpring = _SpringStep(widget.spring);
    }
    _checkActive();
  }

  void _lifecycleChanged(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _checkActive();
  }

  void _checkActive() {
    if (_active) return;
    _gesture.end();
    _ticker.stop();
    _held = false;
    _target = _velocity = Offset.zero;
    _pressVelocity = 0;
    _paint.value = (press: 0, offset: Offset.zero);
    _shade.value = 0;
  }

  void _startTicker() {
    if (!_active || _ticker.isActive) return;
    _elapsed = Duration.zero;
    _ticker.start();
  }

  void _tick(Duration elapsed) {
    final seconds =
        (elapsed - _elapsed).inMicroseconds / Duration.microsecondsPerSecond;
    _elapsed = elapsed;
    if (seconds <= 0) return;

    final pressTarget = _held ? 1.0 : 0.0;
    final springTime = seconds / _timeScale;
    final press = (_held ? _pressSpring : _returnSpring).at(springTime);
    final compression = _paint.value.press - pressTarget;
    var amount = pressTarget + compression * press.x + _pressVelocity * press.v;
    _pressVelocity = compression * press.dx + _pressVelocity * press.dv;

    final travel = (_held ? _followSpring : _returnSpring).at(
      _held ? seconds : springTime,
    );
    final displacement = _paint.value.offset - _target;
    var offset = _target + displacement * travel.x + _velocity * travel.v;
    _velocity = displacement * travel.dx + _velocity * travel.dv;

    if ((amount - pressTarget).abs() < .002 &&
        _pressVelocity.abs() < .05 &&
        (offset - _target).distance < .002 &&
        _velocity.distance < .05) {
      amount = pressTarget;
      offset = _target;
      _pressVelocity = 0;
      _velocity = Offset.zero;
      _ticker.stop();
    }
    _paint.value = (press: amount, offset: offset);
    _shade.value = amount.clamp(0.0, 1.0);
  }

  Matrix4 _transform(double width, double height) {
    final matrix = Matrix4.identity();
    if (width <= 0 || height <= 0) return matrix;
    final pose = _paint.value;
    final press = pose.press * widget.strength;
    final x = pose.offset.dx * widget.strength;
    final y = pose.offset.dy * widget.strength;
    // Transform a single plane around its center. Perspective moves the
    // apparent pivot toward the leading edge and changes opposite edge slopes.
    return matrix
      ..setEntry(0, 0, 1 - .034 * press - .028 * x.abs() - .010 * y.abs())
      ..setEntry(1, 1, 1 - .042 * press - .012 * x.abs() + .012 * y.abs())
      ..setEntry(1, 0, -.085 * x * height / width)
      ..setEntry(3, 0, -.05 * x / width)
      ..setEntry(3, 1, -.018 * y / height)
      ..setEntry(0, 3, .032 * x * width)
      ..setEntry(1, 3, .063 * y * height);
  }

  @override
  Widget build(BuildContext context) {
    final color = widget.color;
    final decoration = color == null
        ? null
        : _CardDecoration(
            color: color,
            radius: widget.radius,
            border: widget.border,
            press: _shade,
            strength: widget.strength,
            dark: prism.Theme.of(context).brightness == Brightness.dark,
          );
    final content = RepaintBoundary(child: widget.child);
    final surface = decoration == null
        ? content
        : RepaintBoundary(
            child: CustomPaint(painter: decoration, child: content),
          );
    return RawGestureDetector(
      behavior: HitTestBehavior.opaque,
      excludeFromSemantics: true,
      gestures: {
        _CardGesture: GestureRecognizerFactoryWithHandlers<_CardGesture>(
          () => _gesture,
          (recognizer) => recognizer
            ..gestureSettings = MediaQuery.maybeGestureSettingsOf(context)
            ..holdToDrag = widget.holdToDrag
            ..draggable = widget.draggable,
        ),
      },
      child: _ElasticTransform(
        motion: _paint,
        matrixForSize: _transform,
        filter: widget.clipContent,
        child: widget.clipContent
            ? ClipRRect(borderRadius: widget.radius, child: surface)
            : surface,
      ),
    );
  }

  @override
  void dispose() {
    for (final route in _routes) {
      route.secondaryAnimation?.removeListener(_checkActive);
    }
    _lifecycle.dispose();
    _ticker.dispose();
    _paint.dispose();
    _shade.dispose();
    super.dispose();
  }
}

/// The transform reads the child's laid-out size and updates painting only.
class _ElasticTransform extends SingleChildRenderObjectWidget {
  const _ElasticTransform({
    required this.motion,
    required this.matrixForSize,
    required this.filter,
    super.child,
  });

  final Listenable motion;
  final bool filter;
  final Matrix4 Function(double width, double height) matrixForSize;

  @override
  RenderTransform createRenderObject(BuildContext context) =>
      _RenderElasticTransform(motion, matrixForSize, filter);

  @override
  void updateRenderObject(
    BuildContext context,
    covariant _RenderElasticTransform renderObject,
  ) => renderObject.update(matrixForSize, filter);
}

class _RenderElasticTransform extends RenderTransform {
  _RenderElasticTransform(this._motion, this._matrixForSize, this._filter)
    : super(
        transform: Matrix4.identity(),
        alignment: Alignment.center,
        transformHitTests: false,
      );

  final Listenable _motion;
  Matrix4 Function(double width, double height) _matrixForSize;

  bool _filter;

  void update(
    Matrix4 Function(double width, double height) callback,
    bool filter,
  ) {
    _matrixForSize = callback;
    _filter = filter;
    _updateTransform();
  }

  void _updateTransform() {
    if (hasSize) {
      final matrix = _matrixForSize(size.width, size.height);
      transform = matrix;
      // Bilinear sampling keeps the original 1 dp rules continuous on tilt.
      filterQuality = _filter && !matrix.isIdentity()
          ? FilterQuality.low
          : null;
    }
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _motion.addListener(_updateTransform);
  }

  @override
  void detach() {
    _motion.removeListener(_updateTransform);
    super.detach();
  }

  @override
  void performLayout() {
    super.performLayout();
    _updateTransform();
  }
}

class _CardDecoration extends CustomPainter {
  _CardDecoration({
    required this.color,
    required this.radius,
    required this.border,
    required this.press,
    required this.strength,
    required this.dark,
  }) : super(repaint: press);

  final Color color;
  final BorderRadius radius;
  final BoxBorder? border;
  final ValueListenable<double> press;
  final double strength;
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final tint = dark ? const Color(0xFFFFFFFF) : const Color(0xFF000000);
    final fill = Color.lerp(
      color,
      tint,
      press.value * .10 * strength * (dark ? .45 : 1),
    )!;
    canvas.drawRRect(radius.toRRect(rect), Paint()..color = fill);
    border?.paint(canvas, rect, borderRadius: radius);
  }

  @override
  bool shouldRepaint(_CardDecoration old) =>
      color != old.color ||
      radius != old.radius ||
      border != old.border ||
      strength != old.strength ||
      dark != old.dark;
}

/// The two basis solutions compose the exact spring step for any current
/// position and velocity. Changing the target never resets either.
class _SpringStep {
  _SpringStep(SpringDescription spring)
    : _position = SpringSimulation(spring, 1, 0, 0),
      _velocity = SpringSimulation(spring, 0, 0, 1);

  final SpringSimulation _position;
  final SpringSimulation _velocity;

  ({double x, double v, double dx, double dv}) at(double seconds) => (
    x: _position.x(seconds),
    v: _velocity.x(seconds),
    dx: _position.dx(seconds),
    dv: _velocity.dx(seconds),
  );
}

class _CardGesture extends OneSequenceGestureRecognizer {
  _CardGesture({
    required this.canStart,
    required this.onDown,
    required this.onMove,
    required this.onEnd,
  }) : super(
         supportedDevices: {PointerDeviceKind.touch, PointerDeviceKind.stylus},
         allowedButtonsFilter: (buttons) => buttons == kPrimaryButton,
       );

  final bool Function() canStart;
  final VoidCallback onDown;
  final ValueChanged<Offset> onMove;
  final VoidCallback onEnd;
  Duration? holdToDrag;
  var draggable = true;
  Timer? _deadline;
  int? _pointer;
  late Offset _origin;
  late double _slop;
  var _accepted = false;

  @override
  bool isPointerAllowed(PointerDownEvent event) =>
      _pointer == null && canStart() && super.isPointerAllowed(event);

  @override
  void handleNonAllowedPointer(PointerDownEvent event) {}

  @override
  void addAllowedPointer(PointerDownEvent event) {
    super.addAllowedPointer(event);
    _pointer = event.pointer;
    _origin = event.localPosition;
    _slop = computeHitSlop(event.kind, gestureSettings);
    _accepted = false;
    final hold = holdToDrag;
    if (draggable && hold != null) {
      _deadline = Timer(hold, () => resolve(GestureDisposition.accepted));
    }
    onDown();
  }

  @override
  void handleEvent(PointerEvent event) {
    if (event is PointerUpEvent || event is PointerCancelEvent) {
      end();
      return;
    }
    if (event is! PointerMoveEvent) return;
    final delta = event.localPosition - _origin;
    if (delta.distance > _slop) {
      if (!draggable || (!_accepted && delta.dx.abs() <= delta.dy.abs())) {
        end();
        return;
      }
      if (!_accepted) resolve(GestureDisposition.accepted);
    }
    if (_pointer != null &&
        draggable &&
        delta.distance >= LedgerMotion.cardTravelSlop) {
      onMove(delta);
    } else if (_pointer != null && draggable) {
      onMove(Offset.zero);
    }
  }

  void end() {
    final pointer = _pointer;
    if (pointer == null) return;
    resolve(GestureDisposition.rejected);
    if (_pointer == pointer) rejectGesture(pointer);
  }

  @override
  void acceptGesture(int pointer) {
    _accepted = true;
    _deadline?.cancel();
  }

  @override
  void rejectGesture(int pointer) {
    if (pointer != _pointer) return;
    _pointer = null;
    _deadline?.cancel();
    stopTrackingPointer(pointer);
    onEnd();
  }

  @override
  void didStopTrackingLastPointer(int pointer) {}

  @override
  void dispose() {
    _deadline?.cancel();
    _pointer = null;
    super.dispose();
  }

  @override
  String get debugDescription => 'elastic card';
}
