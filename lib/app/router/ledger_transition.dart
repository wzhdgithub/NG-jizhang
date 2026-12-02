import 'package:accounting/design_system/tokens.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Connects Android's back gesture to the same controller as the push/pop motion.
class LedgerTransition extends StatefulWidget {
  const LedgerTransition({
    super.key,
    required this.animation,
    required this.child,
    required this.sheet,
  });

  final Animation<double> animation;
  final Widget child;
  final bool sheet;

  @override
  State<LedgerTransition> createState() => _LedgerTransitionState();
}

class _LedgerTransitionState extends State<LedgerTransition>
    with WidgetsBindingObserver {
  ModalRoute<Object?>? _gestureRoute;
  SwipeEdge? _gestureEdge;
  double? _gestureExitStart;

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

  @override
  bool handleStartBackGesture(PredictiveBackEvent backEvent) {
    final route = ModalRoute.of(context);
    if (route == null ||
        !route.isCurrent ||
        !route.popGestureEnabled ||
        MediaQuery.disableAnimationsOf(context)) {
      return false;
    }
    _gestureRoute = route;
    _gestureEdge = backEvent.swipeEdge;
    _gestureExitStart = null;
    route.handleStartBackGesture(progress: 1 - backEvent.progress);
    return true;
  }

  @override
  void handleUpdateBackGestureProgress(PredictiveBackEvent backEvent) {
    _gestureRoute?.handleUpdateBackGestureProgress(
      progress: 1 - backEvent.progress,
    );
  }

  @override
  void handleCancelBackGesture() {
    _gestureRoute?.handleCancelBackGesture();
    _gestureRoute = null;
  }

  @override
  void handleCommitBackGesture() {
    final route = _gestureRoute;
    if (route?.isCurrent == true) {
      // Flutter restarts the route's reverse controller at 1 on commit.
      // Finish from the last rendered position of the gesture.
      _gestureExitStart = widget.animation.value;
    }
    route?.handleCommitBackGesture();
    _gestureRoute = null;
  }

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return widget.child;
    final route = ModalRoute.of(context);
    return AnimatedBuilder(
      animation: widget.animation,
      child: widget.child,
      builder: (context, child) {
        final position = widget.animation.value;
        final interactive = route?.popGestureInProgress == true;
        final progress = interactive
            ? position * (_gestureExitStart ?? 1)
            : LedgerMotion.curve.transform(position);
        final edge = _gestureEdge;
        if (interactive && edge != null && !widget.sheet) {
          final distance = 1 - progress;
          final direction = edge == SwipeEdge.left ? 1 : -1;
          return Transform.translate(
            offset: Offset(44 * direction * distance, 0),
            child: Transform.scale(scale: 1 - .045 * distance, child: child),
          );
        }
        return FractionalTranslation(
          translation: Offset(0, (widget.sheet ? 1.0 : .025) * (1 - progress)),
          child: Opacity(opacity: widget.sheet ? 1 : progress, child: child),
        );
      },
    );
  }
}
