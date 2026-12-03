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
    if (widget.preview) LedgerMotion.haptic(context, confirm: true);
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
    final route = ModalRoute.of(context);
    final coverage = route?.secondaryAnimation ?? kAlwaysDismissedAnimation;
    final duration = LedgerMotion.duration(context, LedgerMotion.standard);
    final dockBottom = padding.bottom + LedgerSpace.md;
    final dockHeight = LedgerDock.heightOf(context);
    return TweenAnimationBuilder<double>(
      tween: Tween(end: keyboard == 0 ? 1 : 0),
      duration: duration,
      curve: LedgerMotion.enter,
      child: navigation,
      builder: (context, keyboardProgress, content) => AnimatedBuilder(
        animation: coverage,
        child: content,
        builder: (context, content) {
          final exposed =
              1 -
              Curves.easeInOut.transform(
                (coverage.value / .86).clamp(0.0, 1.0),
              );
          final progress = keyboardProgress * exposed;
          final travel = (1 - progress) * .35;
          final aboveKeyboard =
              dockBottom + dockHeight * (1 - travel) > keyboard;
          final visible = (progress * 255).round() > 0 && aboveKeyboard;
          final interactive =
              keyboard == 0 && (route?.isCurrent ?? true) && progress == 1;
          final feedbackVisible = _feedback != null && interactive;
          return GlassScene(
            active: visible,
            child: Stack(
              fit: StackFit.expand,
              children: [
                Positioned.fill(bottom: keyboard, child: content!),
                PositionedDirectional(
                  start: padding.left + LedgerSpace.dockGutter,
                  end: padding.right + LedgerSpace.dockGutter,
                  bottom: dockBottom,
                  child: Align(
                    alignment: Alignment.bottomCenter,
                    child: Offstage(
                      offstage: !visible,
                      child: ExcludeFocus(
                        excluding: !interactive,
                        child: ExcludeSemantics(
                          excluding: !interactive,
                          child: IgnorePointer(
                            ignoring: !interactive,
                            child: FractionalTranslation(
                              translation: Offset(0, travel),
                              child: Opacity(
                                opacity: progress,
                                child: LedgerDock(
                                  index: navigation.currentIndex,
                                  onSelected: navigation.goBranch,
                                  onEntry: _openEntry,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                PositionedDirectional(
                  start: LedgerSpace.lg,
                  end: LedgerSpace.lg,
                  bottom:
                      padding.bottom +
                      LedgerDock.heightOf(context) +
                      LedgerSpace.xl,
                  child: Center(
                    child: TweenAnimationBuilder<double>(
                      tween: Tween(end: feedbackVisible ? 1 : 0),
                      duration: duration,
                      curve: LedgerMotion.enter,
                      builder: (context, progress, child) => Offstage(
                        offstage: progress == 0,
                        child: IgnorePointer(
                          child: ExcludeSemantics(
                            excluding: !feedbackVisible,
                            child: FractionalTranslation(
                              translation: Offset(0, .35 * (1 - progress)),
                              child: Opacity(opacity: progress, child: child),
                            ),
                          ),
                        ),
                      ),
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
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
