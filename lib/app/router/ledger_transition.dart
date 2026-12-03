import 'package:accounting/design_system/tokens.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

enum _TransitionStyle { page, sheet, dialog }

/// The shared surface starts at the pressed row or thumbnail. Its source stays
/// in its own route, including when the destination is opened by a deep link.
class LedgerTransitionOrigin {
  const LedgerTransitionOrigin._(
    this._source,
    this._scrollViewport,
    this._viewport,
    this._visibleSpace,
    this._contentAlignment,
  );

  final WeakReference<RenderBox> _source;
  final WeakReference<RenderBox>? _scrollViewport;
  final Size _viewport;
  final Rect _visibleSpace;
  final Alignment _contentAlignment;

  static LedgerTransitionOrigin? capture(
    BuildContext context, {
    double bottomInset = 0,
    Alignment contentAlignment = Alignment.topLeft,
  }) {
    final source = context.findRenderObject();
    if (source is! RenderBox || !source.attached || !source.hasSize) {
      return null;
    }
    final viewport = Scrollable.maybeOf(context)?.context.findRenderObject();
    final media = MediaQuery.of(context);
    final origin = LedgerTransitionOrigin._(
      WeakReference(source),
      viewport is RenderBox ? WeakReference(viewport) : null,
      media.size,
      Rect.fromLTRB(
        media.viewPadding.left,
        media.viewPadding.top,
        media.size.width - media.viewPadding.right,
        media.size.height - media.viewPadding.bottom - bottomInset,
      ),
      contentAlignment,
    );
    return origin.bounds == null ? null : origin;
  }

  Rect? get bounds {
    final source = _source.target;
    if (source == null || !source.attached || !source.hasSize) return null;
    final rect = MatrixUtils.transformRect(
      source.getTransformTo(null),
      Offset.zero & source.size,
    );
    if (!rect.isFinite || rect.isEmpty || !_contains(_visibleSpace, rect)) {
      return null;
    }
    final viewport = _scrollViewport?.target;
    if (_scrollViewport != null) {
      if (viewport == null || !viewport.attached || !viewport.hasSize) {
        return null;
      }
      final scrollBounds = MatrixUtils.transformRect(
        viewport.getTransformTo(null),
        Offset.zero & viewport.size,
      );
      if (!_contains(scrollBounds, rect)) return null;
    }
    return rect;
  }

  static bool _contains(Rect outer, Rect inner) =>
      outer.inflate(.5).contains(inner.topLeft) &&
      outer.inflate(.5).contains(inner.bottomRight);
}

class LedgerPage<T> extends Page<T> {
  const LedgerPage({
    required super.key,
    required this.child,
    required this.duration,
    required this.reverseDuration,
    this.sheet = false,
    this.barrierLabel,
    this.origin,
  });

  final Widget child;
  final Duration duration;
  final Duration reverseDuration;
  final bool sheet;
  final String? barrierLabel;
  final LedgerTransitionOrigin? origin;

  @override
  Route<T> createRoute(BuildContext context) => LedgerPageRoute<T>(
    settings: this,
    builder: (_) => child,
    transitionDuration: duration,
    reverseTransitionDuration: reverseDuration,
    sheet: sheet,
    barrierLabel: barrierLabel,
    origin: origin,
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
  });

  final WidgetBuilder builder;
  final bool sheet;
  final LedgerTransitionOrigin? origin;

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
  Rect? _sourceRect;

  bool get _draggable => false;
  LedgerTransitionOrigin? get _surfaceOrigin => null;

  @override
  void install() {
    super.install();
    _sourceRect = _surfaceOrigin?.bounds;
    animation!.addStatusListener(_onStatus);
    WidgetsBinding.instance.addObserver(_backObserver);
  }

  @override
  bool didPop(T? result) {
    _tracking = false;
    if (_gestureOwner == null) _sourceRect = _surfaceOrigin?.bounds;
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
        !LedgerMotion.enabled(context) ||
        (!_returning && !popGestureEnabled)) {
      return false;
    }
    final resume = _returning;
    _tracking = true;
    _returning = false;
    _fromHandle = fromHandle;
    _anchor = position.value;
    _startProgress = resume ? progress : 0;
    _dragDistance = 0;
    if (!resume) {
      _edge = edge;
      _sourceRect = _surfaceOrigin?.bounds;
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
    controller!.value = (_anchor * (1 - progress) / remaining).clamp(.001, 1.0);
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
  });

  final _LedgerBackMotion<Object?> motion;
  final Animation<double> animation;
  final _TransitionStyle style;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final enabled = LedgerMotion.enabled(context);
    return ClipRect(
      child: LayoutBuilder(
        builder: (context, bounds) => AnimatedBuilder(
          animation: animation,
          child: child,
          builder: (context, child) {
            final progress = enabled ? animation.value : 1.0;
            if (style == _TransitionStyle.sheet) {
              return FractionalTranslation(
                translation: Offset(0, 1 - progress),
                child: child,
              );
            }
            if (style == _TransitionStyle.dialog) {
              return Transform.translate(
                offset: Offset(0, 14 * (1 - progress)),
                child: Transform.scale(
                  scale: .975 + .025 * progress,
                  child: Opacity(opacity: progress, child: child),
                ),
              );
            }
            final size = bounds.biggest;
            final start = progress < 1 ? _sharedBounds(context, bounds) : null;
            final rect = start == null
                ? null
                : Rect.lerp(start, Offset.zero & size, progress);
            final scale = rect == null ? 1.0 : rect.width / size.width;
            final direction = switch (motion._edge) {
              SwipeEdge.left => 1.0,
              SwipeEdge.right => -1.0,
              null =>
                Directionality.of(context) == TextDirection.ltr ? 1.0 : -1.0,
            };
            final colors = LedgerColors.of(context);
            final radius =
                (rect == null ? 18 : LedgerSpace.control.topLeft.x) *
                (1 - progress);
            final content = rect == null
                ? progress
                : ((progress - .08) / .62).clamp(0.0, 1.0);
            final offset = rect == null
                ? Offset(
                    direction *
                        .18 *
                        (1 - progress) *
                        MediaQuery.sizeOf(context).width,
                    0,
                  )
                : motion._surfaceOrigin!._contentAlignment
                      .inscribe(size * scale, rect)
                      .topLeft;
            // Keep the same elements at rest, during motion, and when a row
            // disappears. A parent swap would dispose editor and dialog state.
            return ClipRRect(
              key: motion._surfaceOrigin == null
                  ? null
                  : const ValueKey('ledger-shared-surface'),
              borderRadius: BorderRadius.circular(radius),
              clipBehavior: progress == 1 ? Clip.none : Clip.antiAlias,
              clipper: rect == null
                  ? null
                  : _SurfaceClip(RRect.fromRectXY(rect, radius, radius)),
              child: ColoredBox(
                color: rect == null
                    ? const Color(0x00000000)
                    : Color.lerp(
                        colors.surface.withValues(
                          alpha: (progress * 4).clamp(0, 1),
                        ),
                        colors.background,
                        progress,
                      )!,
                child: Opacity(
                  opacity: content,
                  child: Transform.translate(
                    offset: offset,
                    child: Transform.scale(
                      alignment: Alignment.topLeft,
                      scale: scale,
                      child: child,
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Rect? _sharedBounds(BuildContext context, BoxConstraints constraints) {
    final origin = motion._surfaceOrigin;
    final sourceRect = motion._sourceRect;
    final size = constraints.biggest;
    if (origin == null ||
        sourceRect == null ||
        !size.isFinite ||
        size.isEmpty ||
        MediaQuery.sizeOf(context) != origin._viewport) {
      return null;
    }
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return null;
    final start = sourceRect.shift(-box.localToGlobal(Offset.zero));
    return LedgerTransitionOrigin._contains(Offset.zero & size, start)
        ? start
        : null;
  }
}

class _SurfaceClip extends CustomClipper<RRect> {
  const _SurfaceClip(this.bounds);
  final RRect bounds;

  @override
  RRect getClip(Size size) => bounds;
  @override
  bool shouldReclip(_SurfaceClip oldClipper) => bounds != oldClipper.bounds;
}

class LedgerSheetHandle extends StatelessWidget {
  const LedgerSheetHandle({super.key});

  @override
  Widget build(BuildContext context) {
    final route = ModalRoute.of(context);
    final motion =
        route is _LedgerBackMotion<Object?> &&
            route._draggable &&
            LedgerMotion.enabled(context)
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
