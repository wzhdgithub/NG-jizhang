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
    final brightness = switch (settings.appearance) {
      Appearance.system => media.platformBrightness,
      Appearance.light => Brightness.light,
      Appearance.dark => Brightness.dark,
    };
    final selected = Color(settings.color);
    final seedColor = settings.dynamicColor
        ? device?.accent ?? selected
        : selected;
    return _PrismTheme(
      brightness: brightness,
      seedColor: seedColor,
      child: MediaQuery(
        data: media.copyWith(
          disableAnimations: settings.reduceMotion || media.disableAnimations,
        ),
        child: AnnotatedRegion<SystemUiOverlayStyle>(
          value:
              (brightness == Brightness.dark
                      ? SystemUiOverlayStyle.light
                      : SystemUiOverlayStyle.dark)
                  .copyWith(
                    statusBarColor: const Color(0x00000000),
                    systemNavigationBarColor: const Color(0x00000000),
                    systemNavigationBarContrastEnforced: false,
                  ),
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

class _PrismThemeState extends State<_PrismTheme> {
  late prism.ThemeData _theme = _createTheme();

  prism.ThemeData _createTheme() => prism.ThemeData(
    brightness: widget.brightness,
    colorScheme: prism.ColorScheme.fromSeed(
      seedColor: widget.seedColor,
      brightness: widget.brightness,
    ),
    scaffoldBackgroundColor: LedgerColors.backgroundFor(widget.brightness),
  );

  @override
  void didUpdateWidget(_PrismTheme oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.brightness != oldWidget.brightness ||
        widget.seedColor != oldWidget.seedColor) {
      _theme = _createTheme();
    }
  }

  @override
  Widget build(BuildContext context) =>
      prism.Theme(data: _theme, child: widget.child);
}
