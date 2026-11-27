import 'dart:ui' as ui;

import 'package:accounting/app/theme/visual_settings.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

class GlassScene extends ConsumerWidget {
  const GlassScene({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = ref.watch(
      visualSettingsProvider.select((settings) => settings.glass),
    );
    final lowMemory =
        ref.watch(deviceAppearanceProvider).value?.lowMemory ?? false;
    final enabled =
        mode != GlassMode.off &&
        ui.ImageFilter.isShaderFilterSupported &&
        (mode != GlassMode.automatic || !lowMemory);
    return prism.LiquidGlassScope(
      enabled: enabled,
      quality: mode == GlassMode.ultra
          ? prism.LiquidGlassQuality.ultra
          : prism.LiquidGlassQuality.standard,
      child: prism.LiquidGlassHost(
        enabled: enabled,
        child: prism.LiquidGlassGroup(child: child),
      ),
    );
  }
}
