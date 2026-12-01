import 'package:accounting/design_system/tokens.dart';
import 'package:flutter/widgets.dart';

/// Preserves each branch navigator while only the incoming content animates.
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
  late final _motion = AnimationController(
    vsync: this,
    duration: LedgerMotion.fast,
    value: 1,
  );
  late final _position = _motion
      .drive(CurveTween(curve: LedgerMotion.curve))
      .drive(Tween<Offset>(begin: const Offset(0, .008), end: Offset.zero));

  @override
  void didUpdateWidget(LedgerBranches oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.index != oldWidget.index &&
        !MediaQuery.disableAnimationsOf(context)) {
      _motion.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return ColoredBox(
      color: LedgerColors.of(context).background,
      child: Stack(
        fit: StackFit.expand,
        children: [
          for (final (index, child) in widget.branches.indexed)
            Offstage(
              offstage: index != widget.index,
              child: TickerMode(
                enabled: index == widget.index,
                child: SlideTransition(
                  position: reduceMotion
                      ? const AlwaysStoppedAnimation(Offset.zero)
                      : _position,
                  child: child,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
