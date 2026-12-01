import 'dart:async';

import 'package:accounting/design_system/components.dart';
import 'package:accounting/design_system/glass/ledger_dock.dart';
import 'package:accounting/design_system/glass/ledger_glass.dart';
import 'package:accounting/design_system/tokens.dart';
import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

class LedgerShell extends StatefulWidget {
  const LedgerShell({
    super.key,
    required this.navigation,
    this.preview = false,
  });

  final StatefulNavigationShell navigation;
  final bool preview;

  @override
  State<LedgerShell> createState() => _LedgerShellState();
}

class _LedgerShellState extends State<LedgerShell> {
  Timer? _feedback;
  bool _openingEntry = false;

  Future<void> _openEntry() async {
    if (_openingEntry) return;
    _openingEntry = true;
    final completed = await context.push<bool>('/entry');
    _openingEntry = false;
    if (!mounted || completed != true) return;
    setState(() {
      _feedback?.cancel();
      _feedback = Timer(const Duration(seconds: 2), () {
        setState(() => _feedback = null);
      });
    });
  }

  @override
  void dispose() {
    _feedback?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final padding = MediaQuery.viewPaddingOf(context);
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final colors = context.tones;
    final navigation = widget.navigation;
    return GlassScene(
      active: keyboard == 0,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Positioned.fill(bottom: keyboard, child: navigation),
          if (keyboard == 0)
            PositionedDirectional(
              start: padding.left + LedgerSpace.dockGutter,
              end: padding.right + LedgerSpace.dockGutter,
              bottom: padding.bottom + LedgerSpace.md,
              child: Align(
                alignment: Alignment.bottomCenter,
                child: LedgerDock(
                  index: navigation.currentIndex,
                  onSelected: navigation.goBranch,
                  onEntry: _openEntry,
                ),
              ),
            ),
          if (_feedback != null && keyboard == 0)
            PositionedDirectional(
              start: LedgerSpace.lg,
              end: LedgerSpace.lg,
              bottom:
                  padding.bottom +
                  LedgerDock.heightOf(context) +
                  LedgerSpace.xl,
              child: Center(
                child: Semantics(
                  liveRegion: true,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: colors.balance,
                      borderRadius: LedgerSpace.pill,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: LedgerSpace.md,
                        vertical: LedgerSpace.sm,
                      ),
                      child: Text(
                        widget.preview
                            ? context.strings.entryReviewed
                            : context.strings.entrySaved,
                        style: LedgerType.body(colors.balanceInk),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
