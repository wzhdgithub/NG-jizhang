import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

class AppTheme extends StatelessWidget {
  const AppTheme({super.key, required this.child});

  static const seed = Color(0xFF38604D);
  static final _themes = {
    for (final brightness in Brightness.values)
      brightness: prism.ThemeData(
        colorScheme: prism.ColorScheme.fromSeed(
          seedColor: seed,
          brightness: brightness,
        ),
      ),
  };

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final brightness = MediaQuery.platformBrightnessOf(context);
    return prism.Theme(data: _themes[brightness]!, child: child);
  }
}
