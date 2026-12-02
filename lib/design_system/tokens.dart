import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

export 'package:accounting/design_system/motion.dart';

abstract final class LedgerSpace {
  static const xxs = 4.0;
  static const xs = 8.0;
  static const sm = 12.0;
  static const md = 16.0;
  static const lg = 24.0;
  static const xl = 32.0;
  static const maxWidth = 640.0;
  static const dockMaxWidth = 460.0;
  static const dockHeight = 58.0;
  static const dockGutter = 12.0;
  static const controlHeight = 48.0;
  static final panel = BorderRadius.circular(20);
  static final tile = BorderRadius.circular(14);
  static final pill = BorderRadius.circular(99);
}

class LedgerPaletteBlend extends InheritedWidget {
  const LedgerPaletteBlend({
    super.key,
    required this.darkness,
    required super.child,
  });

  final double darkness;

  @override
  bool updateShouldNotify(LedgerPaletteBlend oldWidget) =>
      darkness != oldWidget.darkness;
}

class LedgerColors {
  LedgerColors.of(BuildContext context)
    : _theme = prism.Theme.of(context),
      _blend = context.dependOnInheritedWidgetOfExactType<LedgerPaletteBlend>();

  final prism.ThemeData _theme;
  final LedgerPaletteBlend? _blend;
  bool get dark => _theme.brightness == Brightness.dark;
  double get _darkness => _blend?.darkness ?? (dark ? 1 : 0);
  Color _color(int light, int dark) =>
      Color.lerp(Color(light), Color(dark), _darkness)!;

  static Color backgroundFor(Brightness brightness) =>
      brightness == Brightness.dark
      ? const Color(0xFF121916)
      : const Color(0xFFF5F6F0);

  Color get background => _theme.scaffoldBackgroundColor;
  Color get surface => _color(0xFFFFFDF7, 0xFF1B2520);
  Color get ink => _color(0xFF152820, 0xFFF1F5EB);
  Color get muted => _color(0xFF51635A, 0xFFA8B8AC);
  Color get line => _color(0xFFD9DFD4, 0xFF37433C);
  Color get accent => _theme.colorScheme.primary;
  Color get accentInk => _theme.colorScheme.onPrimary;
  Color get highlight => Color.alphaBlend(
    accent.withValues(alpha: .12 + .10 * _darkness),
    surface,
  );
  Color get highlightInk => accent;
  Color get balance => _color(0xFF15382E, 0xFF20392E);
  Color get balanceInk => const Color(0xFFF4FAEB);
  Color get balanceMuted => const Color(0xFFC4D8CC);
  Color get positive => _color(0xFF286444, 0xFFA9DCA7);
  Color get warm => _color(0xFF895535, 0xFFEAB68F);
}

abstract final class LedgerType {
  static TextStyle title(Color color) => TextStyle(
    color: color,
    fontSize: 32,
    height: 1.15,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.6,
  );

  static TextStyle section(Color color) => TextStyle(
    color: color,
    fontSize: 20,
    height: 1.25,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.24,
  );

  static TextStyle body(Color color) => TextStyle(
    color: color,
    fontSize: 15,
    height: 1.35,
    fontWeight: FontWeight.w500,
  );

  static TextStyle label(Color color) => TextStyle(
    color: color,
    fontSize: 12,
    height: 1.32,
    fontWeight: FontWeight.w600,
  );

  static TextStyle amount(
    Color color, {
    double size = 16,
    bool emphasized = false,
  }) => TextStyle(
    color: color,
    fontSize: size,
    height: 1.16,
    letterSpacing: size >= 30 ? -0.85 : -0.15,
    fontWeight: emphasized ? FontWeight.w700 : FontWeight.w600,
    fontFeatures: const [FontFeature.tabularFigures()],
  );
}
