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
  static const dockHeight = 54.0;
  static const dockGutter = 12.0;
  static const controlHeight = 48.0;
  static final panel = BorderRadius.circular(16);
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
      ? const Color(0xFF141917)
      : const Color(0xFFF6F7F4);

  Color get background => _theme.scaffoldBackgroundColor;
  Color get surface => _color(0xFFFFFFFF, 0xFF1D2521);
  Color get ink => _color(0xFF17241E, 0xFFEFF4F0);
  Color get muted => _color(0xFF55635C, 0xFFACB9B1);
  Color get line => _color(0xFFDCE2DD, 0xFF38443D);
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
  Color get warm => _color(0xFF9A473B, 0xFFF4AF9E);
}

abstract final class LedgerType {
  static TextStyle title(Color color) => TextStyle(
    color: color,
    fontSize: 28,
    height: 1.15,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.6,
  );

  static TextStyle section(Color color) => TextStyle(
    color: color,
    fontSize: 18,
    height: 1.25,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.24,
  );

  static TextStyle body(Color color) => TextStyle(
    color: color,
    fontSize: 14,
    height: 1.42,
    fontWeight: FontWeight.w400,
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
    fontFeatures: const [
      FontFeature.tabularFigures(),
      FontFeature.liningFigures(),
    ],
  );
}
