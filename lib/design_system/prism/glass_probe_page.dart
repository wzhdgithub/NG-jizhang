import 'package:accounting/design_system/tokens.dart';
import 'package:accounting/l10n/generated/app_localizations.dart';
import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

/// A small render fixture for stage 00 SDK compatibility checks.
class GlassProbePage extends StatefulWidget {
  const GlassProbePage({super.key});

  @override
  State<GlassProbePage> createState() => _GlassProbePageState();
}

class _GlassProbePageState extends State<GlassProbePage> {
  bool _shifted = false;

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context)!;
    final theme = prism.Theme.of(context);
    return prism.Surface(
      color: theme.scaffoldBackgroundColor,
      child: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(strings.glassTitle, style: const TextStyle(fontSize: 24)),
                const SizedBox(height: 24),
                prism.LiquidGlassScope(
                  enabled: true,
                  quality: prism.LiquidGlassQuality.standard,
                  child: prism.LiquidGlassHost(
                    enabled: true,
                    child: SizedBox(
                      width: 270,
                      height: 144,
                      child: Stack(
                        alignment: Alignment.center,
                        fit: StackFit.expand,
                        children: [
                          ColoredBox(color: theme.colorScheme.surface),
                          AnimatedAlign(
                            alignment: Alignment(_shifted ? 0.55 : -0.55, 0),
                            duration: LedgerMotion.duration(
                              context,
                              LedgerMotion.standard,
                            ),
                            curve: LedgerMotion.enter,
                            child: const ColoredBox(
                              color: Color(0xFF44796B),
                              child: SizedBox(width: 48, height: 144),
                            ),
                          ),
                          Center(
                            child: prism.LiquidGlass(
                              style: prism.LiquidGlassStyle.regular(
                                theme.colorScheme,
                              ),
                              child: const SizedBox(width: 194, height: 72),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 24),
                prism.TonalButton(
                  label: strings.moveBackground,
                  onPressed: () => setState(() => _shifted = !_shifted),
                ),
                const SizedBox(height: 12),
                prism.TonalButton(label: strings.back, onPressed: context.pop),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
