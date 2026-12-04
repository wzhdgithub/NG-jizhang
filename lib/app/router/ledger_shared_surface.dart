import 'dart:ui' as ui;

import 'package:accounting/features/security/presentation/privacy_scope.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/glyph.dart';
import 'package:prism_ui/icons/glyph_painter.dart';

enum LedgerSharedSlot { badge, category, amount, attachment }

/// A live anchor. Its ordinary widget keeps its layout and semantics when the
/// route paints the matching visual separately.
class LedgerSharedElement extends SingleChildRenderObjectWidget {
  const LedgerSharedElement(
    this.slot, {
    super.key,
    required super.child,
    this.destination = false,
    this.badge,
    this.radius = 0,
  });

  final LedgerSharedSlot slot;
  final bool destination;
  final LedgerBadgeStyle? badge;
  final double radius;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _Anchor(slot, destination, badge, radius);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) {
    final anchor = renderObject as _Anchor;
    if (anchor.destination != destination) {
      anchor.markNeedsCompositingBitsUpdate();
      anchor.markNeedsPaint();
    }
    anchor
      ..slot = slot
      ..destination = destination
      ..badge = badge
      ..radius = radius;
  }
}

class LedgerBadgeStyle {
  const LedgerBadgeStyle(this.glyph, this.ink, this.fill, this.size);

  final Glyph glyph;
  final Color ink;
  final Color fill;
  final double size;
}

class _Anchor extends RenderProxyBox {
  _Anchor(this.slot, this.destination, this.badge, this.radius);

  LedgerSharedSlot slot;
  bool destination;
  LedgerBadgeStyle? badge;
  double radius;
  final _opacity = LayerHandle<OpacityLayer>();
  bool _suppressed = false;

  set suppressPaint(bool value) {
    _suppressed = value;
    _opacity.layer?.alpha = value ? 0 : 255;
  }

  @override
  bool get alwaysNeedsCompositing => destination && child != null;

  @override
  void paint(PaintingContext context, Offset offset) {
    if (!destination) {
      _opacity.layer = null;
      super.paint(context, offset);
      return;
    }
    final layer = _opacity.layer ??= OpacityLayer();
    layer
      ..offset = offset
      ..alpha = _suppressed ? 0 : 255;
    context.pushLayer(layer, super.paint, Offset.zero);
  }

  @override
  void dispose() {
    _opacity.layer = null;
    super.dispose();
  }
}

class LedgerTransitionOrigin {
  LedgerTransitionOrigin._(
    this._box,
    this._anchors,
    this.viewport,
    this._visibleSpace,
    this._initialBounds,
    this.color,
    this.radius,
  );

  final WeakReference<RenderBox> _box;
  final List<WeakReference<_Anchor>> _anchors;
  final Size viewport;
  final Rect _visibleSpace;
  final Rect _initialBounds;
  final Color color;
  final double radius;

  static LedgerTransitionOrigin? capture(
    BuildContext context, {
    required Color color,
    required double radius,
    double bottomInset = 0,
  }) {
    final box = context.findRenderObject();
    if (box is! RenderBox) return null;
    final bounds = _bounds(box);
    if (bounds == null || !_insideViewport(box, bounds)) return null;
    final media = MediaQuery.of(context);
    final visible = Rect.fromLTRB(
      media.viewPadding.left,
      media.viewPadding.top,
      media.size.width - media.viewPadding.right,
      media.size.height - media.viewPadding.bottom - bottomInset,
    );
    final anchors = _anchorsIn(box, destination: false);
    if (!_contains(visible, bounds) || anchors.isEmpty) return null;
    return LedgerTransitionOrigin._(
      WeakReference(box),
      anchors.map(WeakReference.new).toList(),
      media.size,
      visible,
      bounds,
      color,
      radius,
    );
  }

  bool get available {
    final box = _box.target;
    if (box == null) return false;
    final live = _bounds(box);
    return live != null &&
        _contains(_visibleSpace, live) &&
        _insideViewport(box, live) &&
        _contains(_initialBounds, live) &&
        _contains(live, _initialBounds);
  }

  /// A return can use the same row after it has moved or rebuilt its anchors.
  LedgerTransitionOrigin? currentPosition() {
    final box = _box.target;
    if (box == null) return null;
    final live = _bounds(box);
    if (live == null ||
        !_contains(_visibleSpace, live) ||
        !_insideViewport(box, live)) {
      return null;
    }
    final anchors = _anchorsIn(box, destination: false).toList();
    if (anchors.isEmpty) return null;
    return LedgerTransitionOrigin._(
      _box,
      anchors.map(WeakReference.new).toList(),
      viewport,
      _visibleSpace,
      live,
      color,
      radius,
    );
  }
}

Rect? _bounds(RenderBox box) {
  if (!box.attached || !box.hasSize) return null;
  final rect = MatrixUtils.transformRect(
    box.getTransformTo(null),
    Offset.zero & box.size,
  );
  return rect.isFinite && !rect.isEmpty ? rect : null;
}

bool _contains(Rect outer, Rect inner) =>
    outer.inflate(1).contains(inner.topLeft) &&
    outer.inflate(1).contains(inner.bottomRight);

bool _insideViewport(RenderBox box, Rect rect) {
  for (RenderObject? node = box.parent; node != null; node = node.parent) {
    if (node is RenderOffstage && node.offstage) return false;
    if (node is RenderAbstractViewport && node is RenderBox) {
      final bounds = _bounds(node as RenderBox);
      if (bounds == null || !_contains(bounds, rect)) return false;
    }
  }
  return true;
}

Iterable<_Anchor> _anchorsIn(
  RenderObject node, {
  required bool destination,
}) sync* {
  if (node is RenderOffstage && node.offstage) return;
  if (node is _Anchor && node.destination == destination) {
    yield node;
    return;
  }
  final children = <RenderObject>[];
  node.visitChildren(children.add);
  for (final child in children) {
    yield* _anchorsIn(child, destination: destination);
  }
}

T? _childOfType<T extends RenderObject>(RenderObject node) {
  if (node is T) return node;
  T? found;
  // AnimatedSwitcher paints outgoing values below the current one.
  node.visitChildren((child) => found = _childOfType<T>(child) ?? found);
  return found;
}

/// Paints a page-size layout, a morphing background, and matched elements in
/// that order. Anchors are resolved after layout on the same frame.
class LedgerSharedSurface extends SingleChildRenderObjectWidget {
  const LedgerSharedSurface({
    super.key,
    required this.origin,
    required this.progress,
    required this.direction,
    required this.edge,
    required this.background,
    required super.child,
  });

  final LedgerTransitionOrigin? origin;
  final double progress;
  final double direction;
  final double edge;
  final Color? background;

  @override
  RenderObject createRenderObject(BuildContext context) => _Surface()
    ..update(this, MediaQuery.sizeOf(context), AmountPrivacy.hides(context));

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) {
    (renderObject as _Surface).update(
      this,
      MediaQuery.sizeOf(context),
      AmountPrivacy.hides(context),
    );
  }
}

class _Surface extends RenderProxyBox {
  late LedgerSharedSurface _frame;
  late Size _viewport;
  bool _flightDecided = false;
  bool _fly = false;
  bool _hideAmounts = false;
  final _billSources = <LedgerSharedSlot, _Pose>{};
  final _clipLayer = LayerHandle<ClipRRectLayer>();
  final _pageLayer = LayerHandle<OpacityLayer>();
  Set<_Anchor> _suppressed = {};

  void update(LedgerSharedSurface frame, Size viewport, bool hideAmounts) {
    _frame = frame;
    _viewport = viewport;
    if (_hideAmounts != hideAmounts) {
      _billSources.remove(LedgerSharedSlot.amount);
    }
    _hideAmounts = hideAmounts;
    if (frame.progress == 0 || frame.progress == 1 || frame.origin == null) {
      _flightDecided = false;
      _billSources.clear();
    }
    markNeedsPaint();
  }

  @override
  bool get alwaysNeedsCompositing => child != null;

  @override
  void paint(PaintingContext context, Offset offset) {
    final progress = _frame.progress;
    final background = _frame.background;
    final bounds = Offset.zero & size;
    if (progress == 0) {
      _suppress(const {});
      _clipLayer.layer = null;
      _pageLayer.layer = null;
      return;
    }
    if (progress == 1) {
      _suppress(const {});
      _clipLayer.layer = null;
      _pageLayer.layer = null;
      if (background != null) {
        context.canvas.drawRect(
          bounds.shift(offset),
          Paint()..color = background,
        );
      }
      super.paint(context, offset);
      return;
    }
    final origin = _frame.origin;
    final pairs =
        origin == null || origin.viewport != _viewport || background == null
        ? const <_Match>[]
        : _matches(origin, bounds);
    if (!_flightDecided) {
      _flightDecided = true;
      _fly = pairs.isNotEmpty;
      for (final pair in pairs) {
        if (pair.from is! _Photo) _billSources[pair.target.slot] = pair.from;
      }
    }
    if (!_fly ||
        origin == null ||
        origin.viewport != _viewport ||
        background == null) {
      _suppress(const {});
      _clipLayer.layer = null;
      final shift = Offset(_frame.direction * size.width * (1 - progress), 0);
      _pageLayer.layer = null;
      _paintPage(context, offset + shift, 1, background);
      return;
    }
    final localOrigin = globalToLocal(origin._initialBounds.topLeft);
    final start = localOrigin & origin._initialBounds.size;
    final rect = Rect.lerp(start, bounds, progress)!;
    // A side gesture bends the path without uncovering the source row or
    // changing either endpoint. With no gesture the path is straight.
    final bend = (_frame.edge * 112 * progress * (1 - progress)).clamp(
      start.right - rect.right,
      start.left - rect.left,
    );
    final shift = Offset(bend, 0);
    final radius = origin.radius * (1 - progress);
    final clip = RRect.fromRectXY(rect.shift(shift), radius, radius);
    _clipLayer.layer = context.pushClipRRect(true, offset, bounds, clip, (
      context,
      offset,
    ) {
      final cover = const Interval(0, .22).transform(progress);
      final fill = Color.lerp(origin.color, background, progress)!;
      context.canvas.drawRect(
        clip.outerRect.shift(offset),
        Paint()..color = fill.withValues(alpha: cover),
      );
      if (cover < 1) {
        // Erase only the visuals moved into the flight. The row's caption and
        // trailing decorations remain in place and fade beneath the fill.
        final paint = Paint()..color = fill;
        for (final pair in pairs) {
          context.canvas.drawRect(pair.from.bounds.shift(offset), paint);
        }
      }
    }, oldLayer: _clipLayer.layer);
    _suppress({for (final pair in pairs) pair.target});
    // The metadata and actions occupy their final layout as the shared
    // elements settle, so neither the clip nor the moving amount crosses them.
    final content = pairs.isEmpty
        ? progress
        : const Interval(.93, 1).transform(progress);
    _paintPage(context, offset, content, null);
    for (final pair in pairs) {
      _paintMatch(context.canvas, pair, offset + shift, progress);
    }
  }

  void _suppress(Set<_Anchor> targets) {
    for (final anchor in _suppressed.difference(targets)) {
      anchor.suppressPaint = false;
    }
    for (final anchor in targets.difference(_suppressed)) {
      anchor.suppressPaint = true;
    }
    _suppressed = targets;
  }

  void _paintPage(
    PaintingContext context,
    Offset offset,
    double opacity,
    Color? background,
  ) {
    final alpha = (255 * opacity).round();
    if (alpha == 0) return;
    void paintPage(PaintingContext context, Offset offset) {
      if (background != null) {
        context.canvas.drawRect(offset & size, Paint()..color = background);
      }
      super.paint(context, offset);
    }

    if (alpha == 255) {
      paintPage(context, offset);
    } else {
      _pageLayer.layer = context.pushOpacity(
        offset,
        alpha,
        paintPage,
        oldLayer: _pageLayer.layer,
      );
    }
  }

  List<_Match> _matches(LedgerTransitionOrigin origin, Rect bounds) {
    if (child == null) return const [];
    final zero = localToGlobal(Offset.zero);
    final targets = {
      for (final anchor in _anchorsIn(child!, destination: true))
        anchor.slot: anchor,
    };
    final sources = _billSources.isNotEmpty
        ? _billSources
        : {
            if (origin.available)
              for (final reference in origin._anchors)
                if (reference.target case final source?)
                  source.slot: ?_pose(source, zero),
          };
    return [
      for (final MapEntry(key: slot, value: from) in sources.entries)
        if (!_hideAmounts || slot != LedgerSharedSlot.amount)
          if (targets[slot] case final target?)
            if (_pose(target, zero) case final to?)
              if (_contains(bounds, from.bounds) &&
                  _contains(bounds, to.bounds))
                (target: target, from: from, to: to),
    ];
  }

  @override
  void dispose() {
    _suppress(const {});
    _clipLayer.layer = null;
    _pageLayer.layer = null;
    super.dispose();
  }
}

typedef _Match = ({_Anchor target, _Pose from, _Pose to});

sealed class _Pose {
  const _Pose(this.bounds);
  final Rect bounds;
}

class _Badge extends _Pose {
  const _Badge(super.bounds, this.style, this.radius);
  final LedgerBadgeStyle style;
  final double radius;
}

class _Text extends _Pose {
  _Text(super.bounds, this.span, RenderParagraph paragraph)
    : scale = bounds.height / paragraph.size.height,
      textAlign = paragraph.textAlign,
      textDirection = paragraph.textDirection,
      textScaler = paragraph.textScaler,
      maxLines = paragraph.maxLines,
      ellipsis = paragraph.overflow == TextOverflow.ellipsis ? '…' : null,
      locale = paragraph.locale,
      textWidthBasis = paragraph.textWidthBasis;
  final TextSpan span;
  final double scale;
  final TextAlign textAlign;
  final TextDirection textDirection;
  final TextScaler textScaler;
  final int? maxLines;
  final String? ellipsis;
  final Locale? locale;
  final TextWidthBasis textWidthBasis;
}

class _Photo extends _Pose {
  const _Photo(super.bounds, this.image, this.radius);
  final ui.Image image;
  final double radius;
}

_Pose? _pose(_Anchor anchor, Offset zero) {
  final frame = _bounds(anchor);
  if (frame == null || !_insideViewport(anchor, frame)) return null;
  if (anchor.badge case final badge?) {
    return _Badge(frame.shift(-zero), badge, anchor.radius);
  }
  if (anchor.slot == LedgerSharedSlot.attachment) {
    final render = _childOfType<RenderImage>(anchor);
    final image = render?.image;
    if (render == null || image == null) return null;
    final box = _bounds(render);
    if (box == null || !_contains(frame, box)) return null;
    final native = Size(image.width.toDouble(), image.height.toDouble());
    final fit = applyBoxFit(render.fit ?? BoxFit.scaleDown, native, box.size);
    return _Photo(
      Alignment.center.inscribe(fit.destination, box.shift(-zero)),
      image,
      anchor.radius,
    );
  }
  final paragraph = _childOfType<RenderParagraph>(anchor);
  final rect = paragraph == null ? null : _bounds(paragraph);
  final span = paragraph?.text;
  if (paragraph == null || rect == null || span is! TextSpan) return null;
  return _Text(rect.shift(-zero), span, paragraph);
}

void _paintMatch(Canvas canvas, _Match match, Offset offset, double progress) {
  final rect = Rect.lerp(
    match.from.bounds,
    match.to.bounds,
    progress,
  )!.shift(offset);
  switch ((match.from, match.to)) {
    case (final _Badge a, final _Badge b):
      final radius = ui.lerpDouble(a.radius, b.radius, progress)!;
      canvas.drawRRect(
        RRect.fromRectXY(rect, radius, radius),
        Paint()..color = Color.lerp(a.style.fill, b.style.fill, progress)!,
      );
      final size = Size.square(
        ui.lerpDouble(a.style.size, b.style.size, progress)!,
      );
      final ink = Color.lerp(a.style.ink, b.style.ink, progress)!;
      canvas.save();
      final origin = rect.center - size.center(Offset.zero);
      canvas.translate(origin.dx, origin.dy);
      final same = a.style.glyph == b.style.glyph;
      GlyphPainter(
        glyph: progress < .5 ? a.style.glyph : b.style.glyph,
        fill: 0,
        color: same
            ? ink
            : ink.withValues(alpha: ink.a * (2 * progress - 1).abs()),
      ).paint(canvas, size);
      canvas.restore();
    case (final _Text a, final _Text b):
      _paintText(
        canvas,
        rect,
        a,
        b,
        progress,
        singleLine: match.target.slot == LedgerSharedSlot.amount,
      );
    case (final _Photo a, final _Photo b):
      // Keep the same decoded image throughout the flight. Derive its crop
      // from the interpolated aspect so the photo never stretches.
      final native = Size(b.image.width.toDouble(), b.image.height.toDouble());
      final crop = Alignment.center.inscribe(
        applyBoxFit(BoxFit.cover, native, rect.size).source,
        Offset.zero & native,
      );
      final radius = ui.lerpDouble(a.radius, b.radius, progress)!;
      canvas.save();
      canvas.clipRRect(RRect.fromRectXY(rect, radius, radius));
      canvas.drawImageRect(
        b.image,
        crop,
        rect,
        Paint()..filterQuality = FilterQuality.low,
      );
      canvas.restore();
    default:
      assert(false, 'A shared slot must have the same visual at both ends.');
  }
}

void _paintText(
  Canvas canvas,
  Rect rect,
  _Text a,
  _Text b,
  double progress, {
  required bool singleLine,
}) {
  final same = a.span.text == b.span.text;
  final pose = progress < .5 ? a : b;
  final style = TextStyle.lerp(a.span.style, b.span.style, progress)!;
  final color = style.color;
  final alpha = same ? 1.0 : (2 * progress - 1).abs();
  var scale = ui.lerpDouble(a.scale, b.scale, progress)!;
  final painter = TextPainter(
    text: TextSpan(
      text: pose.span.text,
      style: style.copyWith(color: color?.withValues(alpha: color.a * alpha)),
    ),
    textAlign: pose.textAlign,
    textDirection: pose.textDirection,
    textScaler: pose.textScaler,
    maxLines: pose.maxLines,
    ellipsis: pose.ellipsis,
    locale: pose.locale,
    textWidthBasis: pose.textWidthBasis,
  )..layout(maxWidth: singleLine ? double.infinity : rect.width / scale);
  if (singleLine && painter.width > rect.width / scale) {
    scale = rect.width / painter.width;
  }
  final x = singleLine ? (rect.width - painter.width * scale) / 2 : 0.0;
  canvas.save();
  canvas.translate(rect.left + x, rect.top);
  canvas.scale(scale);
  painter.paint(canvas, Offset(0, (rect.height / scale - painter.height) / 2));
  canvas.restore();
  painter.dispose();
}
