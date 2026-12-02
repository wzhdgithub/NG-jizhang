import 'package:accounting/design_system/tokens.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

class LedgerTransition extends StatefulWidget {
  const LedgerTransition({
    super.key,
    required this.animation,
    required this.secondaryAnimation,
    required this.child,
    this.sheet = false,
    this.dialog = false,
    this.shell = false,
  });

  final Animation<double> animation;
  final Animation<double> secondaryAnimation;
  final Widget child;
  final bool sheet;
  final bool dialog;
  final bool shell;

  @override
  State<LedgerTransition> createState() => _LedgerTransitionState();
}

class _LedgerTransitionState extends State<LedgerTransition>
    with WidgetsBindingObserver {
  ModalRoute<Object?>? _gestureRoute;
  SwipeEdge? _gestureEdge;
  double _handleDrag = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  bool _startGesture(double progress, SwipeEdge? edge) {
    final route = ModalRoute.of(context);
    if (widget.shell ||
        _gestureRoute != null ||
        route == null ||
        !route.isCurrent ||
        !route.popGestureEnabled) {
      return false;
    }
    _gestureRoute = route;
    _gestureEdge = edge;
    route.handleStartBackGesture(progress: 1 - progress);
    return true;
  }

  @override
  bool handleStartBackGesture(PredictiveBackEvent event) =>
      LedgerMotion.enabled(context) &&
      _startGesture(event.progress, event.swipeEdge);

  @override
  void handleUpdateBackGestureProgress(PredictiveBackEvent event) {
    _gestureRoute?.handleUpdateBackGestureProgress(
      progress: 1 - event.progress,
    );
  }

  @override
  void handleCancelBackGesture() {
    final route = _gestureRoute;
    _gestureRoute = null;
    route?.handleCancelBackGesture();
  }

  @override
  void handleCommitBackGesture() {
    final route = _gestureRoute;
    _gestureRoute = null;
    if (route == null) return;
    final navigator = route.navigator;
    if (!route.isCurrent ||
        navigator == null ||
        route.popDisposition == RoutePopDisposition.doNotPop) {
      route.handleCancelBackGesture();
      return;
    }
    // Complete from the same progress for both the page and the page below it.
    // TransitionRoute.handleCommitBackGesture resets the shared controller.
    final animation = route.animation!;
    navigator.pop();
    if (animation.isDismissed) {
      navigator.didStopUserGesture();
      return;
    }
    if (route.isCurrent) {
      route.handleCancelBackGesture();
      return;
    }
    void finish(AnimationStatus status) {
      if (status != AnimationStatus.dismissed) return;
      animation.removeStatusListener(finish);
      if (navigator.mounted) navigator.didStopUserGesture();
    }

    animation.addStatusListener(finish);
  }

  void _dragHandle(double delta) {
    _handleDrag = (_handleDrag + delta).clamp(0.0, double.infinity);
    final height = context.size?.height ?? 1;
    final progress = (_handleDrag / height).clamp(0.0, .95);
    _gestureRoute?.handleUpdateBackGestureProgress(progress: 1 - progress);
  }

  void _releaseHandle(double velocity) {
    if (_handleDrag > 80 || (_handleDrag > 16 && velocity > 420)) {
      handleCommitBackGesture();
    } else {
      handleCancelBackGesture();
    }
  }

  @override
  Widget build(BuildContext context) {
    final child = widget.sheet
        ? _LedgerSheetGesture(transition: this, child: widget.child)
        : widget.child;
    final enabled = LedgerMotion.enabled(context);
    final route = ModalRoute.of(context);
    final backdrop = widget.shell ? LedgerColors.of(context).background : null;
    return AnimatedBuilder(
      animation: Listenable.merge([
        widget.animation,
        widget.secondaryAnimation,
      ]),
      child: child,
      builder: (context, child) {
        final position = widget.animation.value;
        final interactive = route?.popGestureInProgress == true;
        final progress = !enabled
            ? 1.0
            : interactive
            ? position
            : LedgerMotion.enter.transform(position);
        final edge = _gestureEdge;
        final depth = !enabled
            ? 0.0
            : LedgerMotion.enter.transform(widget.secondaryAnimation.value);
        if (widget.sheet) {
          return FractionalTranslation(
            translation: Offset(0, 1 - progress),
            transformHitTests: true,
            child: child,
          );
        }
        if (widget.dialog) {
          return Transform.translate(
            offset: Offset(0, 18 * (1 - progress)),
            child: Transform.scale(
              scale: .97 + .03 * progress,
              child: Opacity(
                opacity: (progress * 1.6).clamp(0.0, 1.0),
                child: child,
              ),
            ),
          );
        }
        final direction = interactive && edge != null
            ? (edge == SwipeEdge.left ? 1 : -1)
            : (Directionality.of(context) == TextDirection.ltr ? 1 : -1);
        final distance = 1 - progress;
        final page = Transform.translate(
          offset: Offset(
            direction * ((interactive ? 52 : 56) * distance - 10 * depth),
            0,
          ),
          child: Transform.scale(
            scale: 1 - .045 * (interactive ? distance : 0) - .016 * depth,
            child: child,
          ),
        );
        return backdrop == null
            ? page
            : ColoredBox(color: backdrop, child: page);
      },
    );
  }
}

class _LedgerSheetGesture extends InheritedWidget {
  const _LedgerSheetGesture({required this.transition, required super.child});

  final _LedgerTransitionState transition;

  @override
  bool updateShouldNotify(_LedgerSheetGesture oldWidget) =>
      transition != oldWidget.transition;
}

class LedgerSheetHandle extends StatelessWidget {
  const LedgerSheetHandle({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context
        .dependOnInheritedWidgetOfExactType<_LedgerSheetGesture>()
        ?.transition;
    final line = Center(
      child: Container(
        width: 32,
        height: 4,
        decoration: BoxDecoration(
          color: LedgerColors.of(context).line,
          borderRadius: LedgerSpace.pill,
        ),
      ),
    );
    return SizedBox(
      height: 16,
      width: double.infinity,
      child: Listener(
        onPointerCancel: state == null
            ? null
            : (_) => state.handleCancelBackGesture(),
        child: GestureDetector(
          excludeFromSemantics: true,
          behavior: HitTestBehavior.opaque,
          onVerticalDragStart: state == null
              ? null
              : (_) {
                  state._handleDrag = 0;
                  state._startGesture(0, null);
                },
          onVerticalDragUpdate: state == null
              ? null
              : (event) => state._dragHandle(event.primaryDelta ?? 0),
          onVerticalDragEnd: state == null
              ? null
              : (event) => state._releaseHandle(event.primaryVelocity ?? 0),
          onVerticalDragCancel: state?.handleCancelBackGesture,
          child: line,
        ),
      ),
    );
  }
}
