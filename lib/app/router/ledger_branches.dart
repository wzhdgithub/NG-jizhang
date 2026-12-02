import 'dart:ui' show lerpDouble;

import 'package:accounting/design_system/tokens.dart';
import 'package:flutter/widgets.dart';

/// Keeps branch navigators mounted while only two surfaces can be on screen.
class LedgerBranches extends StatefulWidget {
  const LedgerBranches({
    super.key,
    required this.index,
    required this.branches,
  });

  final int index;
  final List<Widget> branches;

  @override
  State<LedgerBranches> createState() => _LedgerBranchesState();
}

class _LedgerBranchesState extends State<LedgerBranches>
    with SingleTickerProviderStateMixin {
  late final _motion = AnimationController(vsync: this, value: 1);
  int? _outgoing;
  var _enterFrom = 0.0;
  var _exitFrom = 0.0;
  var _exitTo = 0.0;

  double get _progress => LedgerMotion.enter.transform(_motion.value);
  double get _incomingX => lerpDouble(_enterFrom, 0, _progress)!;
  double get _outgoingX => lerpDouble(_exitFrom, _exitTo, _progress)!;

  @override
  void didUpdateWidget(LedgerBranches oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.index == oldWidget.index) return;

    final duration = LedgerMotion.duration(context, LedgerMotion.standard);
    if (duration == Duration.zero) {
      _outgoing = null;
      _motion.value = 1;
      return;
    }

    final direction =
        (widget.index > oldWidget.index ? 1 : -1) *
        (Directionality.of(context) == TextDirection.ltr ? 1 : -1);
    final oldIncomingX = _incomingX;
    _enterFrom = widget.index == _outgoing && !_motion.isCompleted
        ? _outgoingX
        : direction * 24;
    _exitFrom = oldIncomingX;
    _exitTo = -direction * 12;
    _outgoing = oldWidget.index;
    _motion.duration = duration;
    _motion.forward(from: 0);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!LedgerMotion.enabled(context)) _motion.value = 1;
  }

  @override
  void dispose() {
    _motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final active = widget.index;
    final order = [
      for (final (index, _) in widget.branches.indexed)
        if (index != active) index,
      active,
    ];
    return ColoredBox(
      color: LedgerColors.of(context).background,
      child: ClipRect(
        child: AnimatedBuilder(
          animation: _motion,
          builder: (context, _) => Stack(
            fit: StackFit.expand,
            children: [
              for (final index in order)
                _branch(
                  index,
                  active: index == active,
                  visible:
                      index == active ||
                      (index == _outgoing && !_motion.isCompleted),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _branch(int index, {required bool active, required bool visible}) =>
      Offstage(
        key: ValueKey(index),
        offstage: !visible,
        child: TickerMode(
          enabled: active,
          child: HeroMode(
            enabled: active,
            child: ExcludeFocus(
              excluding: !active,
              child: ExcludeSemantics(
                excluding: !active,
                child: IgnorePointer(
                  ignoring: !active,
                  child: Transform.translate(
                    offset: Offset(active ? _incomingX : _outgoingX, 0),
                    child: RepaintBoundary(child: widget.branches[index]),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
}
