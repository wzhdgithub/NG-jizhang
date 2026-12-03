import 'package:accounting/app/theme/visual_settings.dart';
import 'package:accounting/design_system/tokens.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

class AppTheme extends ConsumerWidget {
  const AppTheme({super.key, required this.child});

  static const seed = Color(0xFF276651);
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(visualSettingsProvider);
    final device = ref.watch(deviceAppearanceProvider).value;
    final media = MediaQuery.of(context);
    final scale = ref.watch(systemMotionScaleProvider).value ?? 1.0;
    final brightness = switch (settings.appearance) {
      Appearance.system => media.platformBrightness,
      Appearance.light => Brightness.light,
      Appearance.dark => Brightness.dark,
    };
    final selected = Color(settings.color);
    final seedColor = settings.dynamicColor
        ? device?.accent ?? selected
        : selected;
    return MediaQuery(
      data: media.copyWith(
        disableAnimations:
            settings.reduceMotion || media.disableAnimations || scale == 0,
      ),
      child: LedgerMotionSettings(
        scale: scale,
        haptics: settings.haptics,
        child: _PrismTheme(
          brightness: brightness,
          seedColor: seedColor,
          child: child,
        ),
      ),
    );
  }
}

class _PrismTheme extends StatefulWidget {
  const _PrismTheme({
    required this.brightness,
    required this.seedColor,
    required this.child,
  });
  final Brightness brightness;
  final Color seedColor;
  final Widget child;

  @override
  State<_PrismTheme> createState() => _PrismThemeState();
}

class _PrismThemeState extends State<_PrismTheme>
    with SingleTickerProviderStateMixin {
  late final _motion = AnimationController(vsync: this, value: 1);
  late prism.ThemeData _target = _createTheme();
  late prism.ThemeData _start = _target;
  late double _targetDarkness = _isDark(widget.brightness);
  late double _startDarkness = _targetDarkness;

  double _isDark(Brightness brightness) =>
      brightness == Brightness.dark ? 1 : 0;

  prism.ThemeData _createTheme() => prism.ThemeData(
    brightness: widget.brightness,
    fontFamily: LedgerType.family,
    fontFamilyFallback: LedgerType.fallback,
    colorScheme: prism.ColorScheme.fromSeed(
      seedColor: widget.seedColor,
      brightness: widget.brightness,
    ),
    scaffoldBackgroundColor: LedgerColors.backgroundFor(widget.brightness),
  );

  double get _progress => LedgerMotion.enter.transform(_motion.value);

  double _darkness(double progress) =>
      _startDarkness + (_targetDarkness - _startDarkness) * progress;

  prism.ThemeData _palette(double progress) {
    if (progress == 1) return _target;
    if (progress == 0) return _start;
    return _target.copyWith(
      colorScheme: prism.ColorScheme.lerp(
        _start.colorScheme,
        _target.colorScheme,
        progress,
      ),
      scaffoldBackgroundColor: Color.lerp(
        _start.scaffoldBackgroundColor,
        _target.scaffoldBackgroundColor,
        progress,
      ),
    );
  }

  @override
  void didUpdateWidget(_PrismTheme oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.brightness == oldWidget.brightness &&
        widget.seedColor == oldWidget.seedColor) {
      return;
    }
    final progress = _progress;
    _start = _palette(progress);
    _startDarkness = _darkness(progress);
    _target = _createTheme();
    _targetDarkness = _isDark(widget.brightness);
    final duration = LedgerMotion.duration(context, LedgerMotion.standard);
    if (duration == Duration.zero) {
      _motion.value = 1;
    } else {
      _motion.duration = duration;
      _motion.forward(from: 0);
    }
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
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _motion,
    child: widget.child,
    builder: (context, child) {
      final palette = _palette(_progress);
      return LedgerPaletteBlend(
        darkness: _darkness(_progress),
        child: prism.Theme(
          data: palette,
          child: AnnotatedRegion<SystemUiOverlayStyle>(
            value:
                (palette.brightness == Brightness.dark
                        ? SystemUiOverlayStyle.light
                        : SystemUiOverlayStyle.dark)
                    .copyWith(
                      // Match the interpolated edge-to-edge surface during a theme change.
                      statusBarIconBrightness:
                          palette.scaffoldBackgroundColor.computeLuminance() <
                              .179
                          ? Brightness.light
                          : Brightness.dark,
                      statusBarColor: const Color(0x00000000),
                      systemNavigationBarColor: const Color(0x00000000),
                      systemNavigationBarContrastEnforced: false,
                    ),
            child: DefaultTextStyle(
              style: LedgerType.body(palette.colorScheme.onSurface),
              child: child!,
            ),
          ),
        ),
      );
    },
  );
}
