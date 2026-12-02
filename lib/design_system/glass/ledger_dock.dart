import 'package:accounting/design_system/components.dart';
import 'package:accounting/design_system/ledger_glyphs.dart';
import 'package:accounting/design_system/tokens.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/glyph_icon.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

List<prism.NavigationDockDestination> ledgerDestinations(BuildContext context) {
  final strings = context.strings;
  return [
    prism.NavigationDockDestination(
      glyph: LedgerGlyphs.book,
      label: strings.ledger,
    ),
    prism.NavigationDockDestination(
      glyph: LedgerGlyphs.chart,
      label: strings.statistics,
    ),
    prism.NavigationDockDestination(
      glyph: LedgerGlyphs.wallet,
      label: strings.assets,
    ),
    prism.NavigationDockDestination(
      glyph: LedgerGlyphs.person,
      label: strings.profile,
    ),
  ];
}

class LedgerDock extends StatelessWidget {
  const LedgerDock({
    super.key,
    required this.index,
    required this.onSelected,
    required this.onEntry,
  });

  final int index;
  final ValueChanged<int> onSelected;
  final VoidCallback onEntry;

  static double contentInset(BuildContext context) => heightOf(context) + 30;

  static double heightOf(BuildContext context) =>
      LedgerSpace.dockHeight +
      (2 * (MediaQuery.textScalerOf(context).scale(12) - 12)).clamp(0, 36);

  @override
  Widget build(BuildContext context) {
    final colors = context.tones;
    final destinations = ledgerDestinations(context);
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final glass = prism.LiquidGlassScope.of(context);
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: LedgerSpace.dockMaxWidth),
      child: SizedBox(
        height: heightOf(context),
        child: Row(
          children: [
            Expanded(
              child: RepaintBoundary(
                child: LayoutBuilder(
                  builder: (context, bounds) {
                    // Prism's lens is at least 84 dp wide. On a narrow bar it
                    // covers part of the adjacent destination's icon.
                    final compact = bounds.maxWidth < 260;
                    final largeLabels =
                        MediaQuery.textScalerOf(context).scale(12) > 16;
                    return compact || reduceMotion || largeLabels
                        ? _StillDock(
                            destinations: destinations,
                            index: index,
                            onSelected: onSelected,
                          )
                        : prism.FloatingNavigationBar(
                            destinations: destinations,
                            selectedIndex: index,
                            onSelected: onSelected,
                          );
                  },
                ),
              ),
            ),
            const SizedBox(width: LedgerSpace.xs),
            Semantics(
              label: context.strings.quickEntry,
              button: true,
              excludeSemantics: true,
              onTap: onEntry,
              child: _EntryControl(
                glass: glass,
                colors: colors,
                onEntry: onEntry,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EntryControl extends StatelessWidget {
  const _EntryControl({
    required this.glass,
    required this.colors,
    required this.onEntry,
  });

  final bool glass;
  final LedgerColors colors;
  final VoidCallback onEntry;

  @override
  Widget build(BuildContext context) {
    final control = prism.PressSurface(
      fill: glass ? const Color(0x00000000) : colors.accent,
      shape: prism.AppShape.full,
      onPressed: onEntry,
      child: SizedBox.square(
        dimension: LedgerSpace.dockHeight,
        child: Center(
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: colors.accent,
              shape: BoxShape.circle,
            ),
            child: SizedBox.square(
              dimension: glass ? 40 : 48,
              child: Center(
                child: GlyphIcon(
                  LedgerGlyphs.add,
                  size: 25,
                  color: colors.accentInk,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    final surface = glass
        ? prism.LiquidGlass(
            style: prism.LiquidGlassStyle.tinted(
              prism.Theme.of(context).colorScheme,
              colors.accent,
            ),
            child: control,
          )
        : control;
    return prism.ElasticPress(
      enabled: !MediaQuery.disableAnimationsOf(context),
      maxGrowth: 6,
      child: surface,
    );
  }
}

class _StillDock extends StatelessWidget {
  const _StillDock({
    required this.destinations,
    required this.index,
    required this.onSelected,
  });

  final List<prism.NavigationDockDestination> destinations;
  final int index;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    final colors = context.tones;
    final tabs = Padding(
      padding: const EdgeInsets.all(2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (position, destination) in destinations.indexed)
            Expanded(
              child: prism.PressSurface(
                fill: position == index
                    ? colors.highlight
                    : const Color(0x00000000),
                shape: prism.AppShape.full,
                padding: const EdgeInsets.symmetric(horizontal: 2),
                selected: position == index,
                onPressed: () => onSelected(position),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    GlyphIcon(
                      destination.glyph,
                      size: 21,
                      color: position == index
                          ? colors.highlightInk
                          : colors.ink,
                    ),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        destination.label,
                        maxLines: 1,
                        style: LedgerType.label(
                          position == index ? colors.highlightInk : colors.ink,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
    return prism.LiquidGlassScope.of(context)
        ? prism.LiquidGlass(
            style: prism.LiquidGlassStyle.pill(
              prism.Theme.of(context).colorScheme,
            ),
            child: tabs,
          )
        : DecoratedBox(
            decoration: BoxDecoration(
              color: colors.surface,
              borderRadius: LedgerSpace.pill,
              border: Border.all(color: colors.line),
            ),
            child: tabs,
          );
  }
}
