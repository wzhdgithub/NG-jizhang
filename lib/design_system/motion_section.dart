import 'package:accounting/design_system/tokens.dart';
import 'package:flutter/widgets.dart';

class LedgerReveal extends StatelessWidget {
  const LedgerReveal({super.key, required this.child, this.animate = true});

  final Widget child;
  final bool animate;

  @override
  Widget build(BuildContext context) {
    final duration = LedgerMotion.duration(context, LedgerMotion.quick);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: animate && duration != Duration.zero ? 0 : 1, end: 1),
      duration: duration,
      curve: LedgerMotion.enter,
      builder: (context, progress, child) {
        final position = duration == Duration.zero ? 1.0 : progress;
        return Transform.translate(
          offset: Offset(0, 4 * (1 - position)),
          transformHitTests: false,
          child: Opacity(opacity: .80 + .20 * position, child: child),
        );
      },
      child: child,
    );
  }
}

class LedgerSection extends StatefulWidget {
  const LedgerSection({
    super.key,
    required this.child,
    this.duration = LedgerMotion.standard,
  });

  final Widget? child;
  final Duration duration;

  @override
  State<LedgerSection> createState() => _LedgerSectionState();
}

class _LedgerSectionState extends State<LedgerSection> {
  final _contentKey = GlobalKey();

  @override
  Widget build(BuildContext context) {
    final content = KeyedSubtree(
      key: _contentKey,
      child: widget.child ?? const SizedBox.shrink(),
    );
    final time = LedgerMotion.duration(context, widget.duration);
    if (time == Duration.zero) return content;
    return AnimatedSize(
      duration: time,
      curve: LedgerMotion.enter,
      alignment: Alignment.topCenter,
      child: content,
    );
  }
}

/// A determinate track whose value only changes paint, so related controls
/// and task results keep the same layout during progress updates.
class LedgerProgress extends StatelessWidget {
  const LedgerProgress({
    super.key,
    required this.fraction,
    required this.label,
    required this.value,
    required this.track,
    required this.fill,
    this.height = 7,
  });

  final double fraction;
  final String label;
  final String value;
  final Color track;
  final Color fill;
  final double height;

  @override
  Widget build(BuildContext context) => Semantics(
    label: label,
    value: value,
    child: RepaintBoundary(
      child: SizedBox(
        height: height,
        width: double.infinity,
        child: TweenAnimationBuilder<double>(
          tween: Tween(end: fraction.clamp(0.0, 1.0)),
          duration: LedgerMotion.duration(context, LedgerMotion.standard),
          curve: LedgerMotion.enter,
          builder: (_, fraction, _) =>
              CustomPaint(painter: _ProgressTrack(fraction, track, fill)),
        ),
      ),
    ),
  );
}

class _ProgressTrack extends CustomPainter {
  const _ProgressTrack(this.fraction, this.track, this.fill);

  final double fraction;
  final Color track;
  final Color fill;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final shape = RRect.fromRectAndRadius(
      rect,
      Radius.circular(size.height / 2),
    );
    final paint = Paint()..color = track;
    canvas.drawRRect(shape, paint);
    if (fraction == 0) return;
    canvas.save();
    canvas.clipRRect(shape);
    canvas.drawRect(
      Rect.fromLTWH(0, 0, size.width * fraction, size.height),
      paint..color = fill,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_ProgressTrack old) =>
      old.fraction != fraction || old.track != track || old.fill != fill;
}

class LedgerStatus extends StatelessWidget {
  const LedgerStatus(this.message, {super.key, this.style});

  final String? message;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final text = message;
    return LedgerSection(
      child: text == null
          ? null
          : Padding(
              padding: const EdgeInsets.symmetric(vertical: LedgerSpace.xxs),
              child: Semantics(
                liveRegion: true,
                child: text.contains('\n')
                    ? Text(text, style: style)
                    : LedgerMotionSwap(
                        alignment: AlignmentDirectional.centerStart,
                        offset: const Offset(0, .20),
                        child: Text(text, key: ValueKey(text), style: style),
                      ),
              ),
            ),
    );
  }
}
