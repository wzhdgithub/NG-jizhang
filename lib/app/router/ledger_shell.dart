import 'dart:async';

import 'package:accounting/design_system/components.dart';
import 'package:accounting/design_system/glass/ledger_dock.dart';
import 'package:accounting/design_system/glass/ledger_glass.dart';
import 'package:accounting/design_system/tokens.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;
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
  final _scrolling = ValueNotifier(false);

  bool _trackScroll(ScrollNotification event) {
    if (event.depth != 0 || event.metrics.axis != Axis.vertical) return false;
    if (event is UserScrollNotification) {
      _scrolling.value = event.direction != ScrollDirection.idle;
    }
    return false;
  }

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
    _scrolling.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final padding = MediaQuery.viewPaddingOf(context);
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final colors = context.tones;
    final navigation = widget.navigation;
    final dockVisible = keyboard == 0;
    final feedbackVisible = _feedback != null && dockVisible;
    final duration = LedgerMotion.duration(context, LedgerMotion.standard);
    return GlassScene(
      active: dockVisible && (ModalRoute.isCurrentOf(context) ?? true),
      child: Stack(
        fit: StackFit.expand,
        children: [
          Positioned.fill(
            bottom: keyboard,
            child: NotificationListener<ScrollNotification>(
              onNotification: _trackScroll,
              child: navigation,
            ),
          ),
          PositionedDirectional(
            start: padding.left + LedgerSpace.dockGutter,
            end: padding.right + LedgerSpace.dockGutter,
            bottom: padding.bottom + LedgerSpace.xs,
            child: Align(
              alignment: Alignment.bottomCenter,
              child: TweenAnimationBuilder<double>(
                tween: Tween(end: dockVisible ? 1 : 0),
                duration: duration,
                curve: LedgerMotion.enter,
                child: ValueListenableBuilder<bool>(
                  valueListenable: _scrolling,
                  builder: (context, scrolling, _) => LedgerDock(
                    index: navigation.currentIndex,
                    onSelected: (index) {
                      _scrolling.value = false;
                      navigation.goBranch(index);
                    },
                    onEntry: _openEntry,
                    scrolling: scrolling,
                  ),
                ),
                builder: (context, progress, child) => Offstage(
                  offstage: progress == 0,
                  child: ExcludeFocus(
                    excluding: !dockVisible,
                    child: ExcludeSemantics(
                      excluding: !dockVisible,
                      child: IgnorePointer(
                        ignoring: !dockVisible,
                        child: FractionalTranslation(
                          translation: Offset(0, 1 - progress),
                          child: Opacity(opacity: progress, child: child),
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
                padding.bottom + LedgerDock.heightOf(context) + LedgerSpace.xl,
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
  }
}
