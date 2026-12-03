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
  static final control = BorderRadius.circular(12);
  static final tile = BorderRadius.circular(10);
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
      ? const Color(0xFF111A16)
      : const Color(0xFFF0F5F1);

  Color get background => _theme.scaffoldBackgroundColor;
  Color get surface => _color(0xFFFFFFFF, 0xFF1A2922);
  Color get ink => _color(0xFF10241B, 0xFFEFF4F0);
  Color get muted => _color(0xFF52625A, 0xFFACB9B1);
  Color get line => _color(0xFFDCE8E0, 0xFF38443D);
  Color get accent => _theme.colorScheme.primary;
  Color get accentInk => _theme.colorScheme.onPrimary;
  Color get highlight => Color.alphaBlend(
    accent.withValues(alpha: .12 + .10 * _darkness),
    surface,
  );
  Color get highlightInk => accent;
  Color get balance => _color(0xFF0B4936, 0xFF173B2E);
  Color get balanceInk => const Color(0xFFF6FFFA);
  Color get balanceMuted => const Color(0xFFCCE4D8);
  Color get positive => _color(0xFF146848, 0xFF9CDFB4);
  Color get gold => _color(0xFFBF8734, 0xFFF2C273);
  Color get softGreen => _color(0xFFDDEBE4, 0xFF2B4437);
  Color get warm => _color(0xFFB44233, 0xFFF5AA97);
}

abstract final class LedgerType {
  static const family = 'Ledger Sans';
  static const fallback = ['Ledger Han', 'sans-serif'];

  static const titleSize = 28.0;
  static const navigationSize = 18.0;

  static TextStyle title(Color color) => _style(color, titleSize, 700, 1.18);
  static TextStyle section(Color color) =>
      _style(color, navigationSize, 650, 1.26);
  static TextStyle body(Color color) => _style(color, 14, 400, 1.42);
  static TextStyle item(Color color) => _style(color, 14, 600, 1.38);
  static TextStyle label(Color color) => _style(color, 12, 450, 1.35);

  static TextStyle amount(
    Color color, {
    double size = 16,
    bool emphasized = false,
  }) => _style(color, size, emphasized ? 750 : 650, 1.20).copyWith(
    fontFeatures: const [
      FontFeature.tabularFigures(),
      FontFeature.liningFigures(),
    ],
  );

  static TextStyle _style(
    Color color,
    double size,
    double weight,
    double height,
  ) => TextStyle(
    color: color,
    fontFamily: family,
    fontFamilyFallback: fallback,
    fontSize: size,
    height: height,
    fontWeight: FontWeight.values[(weight / 100).round() - 1],
    fontVariations: [FontVariation('wght', weight)],
  );
}
