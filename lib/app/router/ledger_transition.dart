import 'package:accounting/app/router/ledger_shared_surface.dart';
import 'package:accounting/design_system/tokens.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

export 'ledger_shared_surface.dart' show LedgerTransitionOrigin;

enum _TransitionStyle { page, sheet, dialog }

class LedgerPage<T> extends Page<T> {
  const LedgerPage({
    required super.key,
    required this.child,
    required this.duration,
    required this.reverseDuration,
    this.sheet = false,
    this.barrierLabel,
    this.origin,
    this.background,
  });

  final Widget child;
  final Duration duration;
  final Duration reverseDuration;
  final bool sheet;
  final String? barrierLabel;
  final LedgerTransitionOrigin? origin;
  final Color Function(BuildContext)? background;

  @override
  Route<T> createRoute(BuildContext context) => LedgerPageRoute<T>(
    settings: this,
    builder: (_) => child,
    transitionDuration: duration,
    reverseTransitionDuration: reverseDuration,
    sheet: sheet,
    barrierLabel: barrierLabel,
    origin: origin,
    background: background,
  );
}

class LedgerPageRoute<T> extends PageRoute<T> with _LedgerBackMotion<T> {
  LedgerPageRoute({
    super.settings,
    required this.builder,
    required this.transitionDuration,
    required this.reverseTransitionDuration,
    this.sheet = false,
    this.barrierLabel,
    this.origin,
    this.background,
  });

  final WidgetBuilder builder;
  final bool sheet;
  final LedgerTransitionOrigin? origin;
  final Color Function(BuildContext)? background;

  @override
  final Duration transitionDuration;
  @override
  final Duration reverseTransitionDuration;
  @override
  final String? barrierLabel;
  @override
  Color? get barrierColor => sheet ? const Color(0x720B1711) : null;
  @override
  bool get barrierDismissible => sheet;
  @override
  bool get opaque => !sheet;
  @override
  bool get maintainState => true;
  @override
  bool get allowSnapshotting => false;
  @override
  bool get _draggable => sheet;
  @override
  LedgerTransitionOrigin? get _surfaceOrigin => origin;

  @override
  Widget buildModalBarrier() {
    if (!sheet || offstage) return super.buildModalBarrier();
    final color = barrierColor!;
    return AnimatedBuilder(
      animation: animation!,
      builder: (context, _) => ModalBarrier(
        color: color.withValues(alpha: color.a * _progress(animation!.value)),
        dismissible: barrierDismissible,
        semanticsLabel: barrierLabel,
        barrierSemanticsDismissible: semanticsDismissible,
      ),
    );
  }

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    final page = settings;
    return page is LedgerPage<T> ? page.child : builder(context);
  }

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => _LedgerTransition(
    motion: this,
    animation: animation,
    style: sheet ? _TransitionStyle.sheet : _TransitionStyle.page,
    background: background?.call(context),
    child: child,
  );
}

class LedgerDialogRoute<T> extends RawDialogRoute<T> with _LedgerBackMotion<T> {
  LedgerDialogRoute({
    required super.pageBuilder,
    required super.barrierLabel,
    required super.transitionDuration,
    super.barrierColor = const Color(0x66000000),
  });

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => _LedgerTransition(
    motion: this,
    animation: animation,
    style: _TransitionStyle.dialog,
    child: child,
  );
}

// The controller already belongs to the Navigator. Android and the sheet handle
// feed that same controller, and a commit lets the normal pop finish from there.
mixin _LedgerBackMotion<T> on ModalRoute<T> {
  late final _backObserver = _LedgerBackObserver(this);
  NavigatorState? _gestureOwner;
  SwipeEdge? _edge;
  bool _tracking = false;
  bool _returning = false;
  bool _fromHandle = false;
  double _anchor = 1;
  double _startProgress = 0;
  double _dragDistance = 0;
  LedgerTransitionOrigin? _activeOrigin;
  double? _exitFrom;
  double _exitVisual = 1;
  double? _committedAt;

  double _progress(double value) {
    if (_gestureOwner != null) {
      final committedAt = _committedAt;
      if (committedAt == null || committedAt == 0) return value;
      final elapsed = (1 - value / committedAt).clamp(0.0, 1.0);
      return committedAt * (1 - elapsed * (.7 + .3 * elapsed));
    }
    final exitFrom = _exitFrom;
    if (exitFrom != null) {
      if (exitFrom == 0) return 0;
      return _exitVisual *
          (1 -
              LedgerMotion.exitCurve.transform(
                (1 - value / exitFrom).clamp(0, 1),
              ));
    }
    return LedgerMotion.enter.transform(value);
  }

  void _resolveOrigin({bool returning = false}) {
    final origin = _surfaceOrigin;
    _activeOrigin = returning
        ? origin?.currentPosition()
        : origin?.available == true
        ? origin
        : null;
  }

  bool get _draggable => false;
  LedgerTransitionOrigin? get _surfaceOrigin => null;

  @override
  void install() {
    super.install();
    _resolveOrigin();
    animation!.addStatusListener(_onStatus);
    WidgetsBinding.instance.addObserver(_backObserver);
  }

  @override
  bool didPop(T? result) {
    if (willHandlePopInternally) return super.didPop(result);
    _tracking = false;
    if (_gestureOwner != null) {
      _committedAt = controller!.value;
    } else {
      final value = controller!.value;
      _exitVisual = _progress(value);
      _exitFrom = value;
      // An interrupted entrance must keep its current geometry.
      if (value == 1) _resolveOrigin(returning: true);
    }
    return super.didPop(result);
  }

  @override
  void didChangeNext(Route<dynamic>? nextRoute) {
    super.didChangeNext(nextRoute);
    if (nextRoute != null && _tracking) _cancel();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(_backObserver);
    animation?.removeStatusListener(_onStatus);
    _releaseOwner();
    super.dispose();
  }

  bool _start(double progress, SwipeEdge? edge, {bool fromHandle = false}) {
    final nav = navigator;
    final context = subtreeContext;
    final position = controller;
    if (nav == null ||
        context == null ||
        position == null ||
        _tracking ||
        !isCurrent ||
        popDisposition != RoutePopDisposition.pop ||
        (!fromHandle && !LedgerMotion.enabled(context)) ||
        (!_returning && !popGestureEnabled)) {
      return false;
    }
    final resume = _returning;
    _tracking = true;
    _returning = false;
    _fromHandle = fromHandle;
    _anchor = position.value;
    _startProgress = progress;
    _dragDistance = 0;
    if (!resume) {
      _edge = edge;
      _resolveOrigin(returning: true);
      _gestureOwner = nav;
      nav.didStartUserGesture();
    }
    position.stop();
    _update(progress);
    return true;
  }

  void _update(double progress) {
    if (!_tracking || !isCurrent) return;
    final remaining = (1 - _startProgress).clamp(.001, 1.0);
    final back = progress >= _startProgress
        ? _anchor * (1 - progress) / remaining
        : _anchor + (1 - _anchor) * (1 - progress / _startProgress);
    controller!.value = back.clamp(.001, 1.0);
  }

  void _cancel() {
    if (!_tracking) return;
    _tracking = false;
    final position = controller!;
    if (position.isCompleted) {
      _releaseOwner();
      return;
    }
    _returning = true;
    position.animateTo(
      1,
      duration: reverseTransitionDuration * (1 - position.value),
      curve: LedgerMotion.enter,
    );
  }

  void _commit() {
    if (!_tracking) return;
    final nav = navigator;
    if (!isCurrent ||
        nav == null ||
        popDisposition != RoutePopDisposition.pop) {
      _cancel();
      return;
    }
    _tracking = false;
    nav.pop<T>();
  }

  void _onStatus(AnimationStatus status) {
    if (_tracking) return;
    if (status == AnimationStatus.completed ||
        status == AnimationStatus.dismissed) {
      _releaseOwner();
    }
  }

  void _releaseOwner() {
    final nav = _gestureOwner;
    _gestureOwner = null;
    _edge = null;
    _returning = false;
    _fromHandle = false;
    _committedAt = null;
    if (nav != null && nav.mounted) nav.didStopUserGesture();
  }

  void _drag(double delta, double height) {
    if (!_tracking || !_fromHandle) return;
    _dragDistance = (_dragDistance + delta).clamp(0, double.infinity);
    _update((_dragDistance / height).clamp(0, .95));
  }

  void _endDrag(double velocity) {
    if (!_fromHandle) return;
    if (_dragDistance > 80 || (_dragDistance > 16 && velocity > 420)) {
      _commit();
    } else {
      _cancel();
    }
  }
}

class _LedgerBackObserver with WidgetsBindingObserver {
  const _LedgerBackObserver(this.motion);
  final _LedgerBackMotion<Object?> motion;

  @override
  bool handleStartBackGesture(PredictiveBackEvent event) =>
      (motion._tracking && motion._fromHandle && motion.isCurrent) ||
      motion._start(event.progress, event.swipeEdge);

  @override
  void handleUpdateBackGestureProgress(PredictiveBackEvent event) {
    if (!motion._fromHandle) motion._update(event.progress);
  }

  @override
  void handleCancelBackGesture() {
    if (!motion._fromHandle) motion._cancel();
  }

  @override
  void handleCommitBackGesture() {
    if (!motion._fromHandle) motion._commit();
  }
}

class _LedgerTransition extends StatelessWidget {
  const _LedgerTransition({
    required this.motion,
    required this.animation,
    required this.style,
    required this.child,
    this.background,
  });

  final Color? background;
  final _LedgerBackMotion<Object?> motion;
  final Animation<double> animation;
  final _TransitionStyle style;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final enabled = LedgerMotion.enabled(context);
    final leading = Directionality.of(context) == TextDirection.ltr
        ? 1.0
        : -1.0;
    return ClipRect(
      child: AnimatedBuilder(
        animation: animation,
        child: child,
        builder: (context, child) {
          final progress = enabled || motion._fromHandle
              ? motion._progress(animation.value)
              : 1.0;
          final edge = switch (motion._edge) {
            SwipeEdge.left => 1.0,
            SwipeEdge.right => -1.0,
            null => 0.0,
          };
          final moving = progress < 1;
          final direction = edge == 0 ? leading : edge;
          // Hold the existing focus on cancellation, while preventing a second
          // pointer action from targeting geometry that is still moving.
          final content = IgnorePointer(
            ignoring: moving && !motion._fromHandle,
            child: ExcludeSemantics(excluding: moving, child: child),
          );
          return switch (style) {
            _TransitionStyle.sheet => FractionalTranslation(
              translation: Offset(0, 1 - progress),
              child: content,
            ),
            _TransitionStyle.dialog => Transform.translate(
              offset: Offset(0, 10 * (1 - progress)),
              child: Opacity(opacity: progress, child: content),
            ),
            _TransitionStyle.page when background == null =>
              FractionalTranslation(
                translation: Offset(direction * (1 - progress), 0),
                child: ColoredBox(
                  color: LedgerColors.of(context).background,
                  child: content,
                ),
              ),
            _TransitionStyle.page => LedgerSharedSurface(
              origin: motion._activeOrigin,
              progress: progress,
              direction: direction,
              edge: edge,
              background: background,
              child: content,
            ),
          };
        },
      ),
    );
  }
}

class LedgerSheetHandle extends StatelessWidget {
  const LedgerSheetHandle({super.key});

  @override
  Widget build(BuildContext context) {
    final route = ModalRoute.of(context);
    final motion = route is _LedgerBackMotion<Object?> && route._draggable
        ? route
        : null;
    return SizedBox(
      height: 24,
      width: double.infinity,
      child: Listener(
        onPointerCancel: motion == null
            ? null
            : (_) {
                if (motion._fromHandle) motion._cancel();
              },
        child: GestureDetector(
          excludeFromSemantics: true,
          behavior: HitTestBehavior.opaque,
          onVerticalDragStart: motion == null
              ? null
              : (_) => motion._start(0, null, fromHandle: true),
          onVerticalDragUpdate: motion == null
              ? null
              : (event) => motion._drag(
                  event.primaryDelta ?? 0,
                  MediaQuery.sizeOf(context).height,
                ),
          onVerticalDragEnd: motion == null
              ? null
              : (event) => motion._endDrag(event.primaryVelocity ?? 0),
          onVerticalDragCancel: motion == null
              ? null
              : () {
                  if (motion._fromHandle) motion._cancel();
                },
          child: Center(
            child: Container(
              width: 32,
              height: 4,
              decoration: BoxDecoration(
                color: LedgerColors.of(context).line,
                borderRadius: LedgerSpace.pill,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
