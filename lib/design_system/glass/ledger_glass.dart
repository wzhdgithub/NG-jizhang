import 'dart:ui' as ui;

import 'package:accounting/app/theme/visual_settings.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

class GlassScene extends ConsumerWidget {
  const GlassScene({super.key, required this.child, this.active = true});

  final Widget child;
  final bool active;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = ref.watch(
      visualSettingsProvider.select((settings) => settings.glass),
    );
    final lowMemory =
        mode == GlassMode.automatic &&
        ref.watch(
              deviceAppearanceProvider.select(
                (state) => state.value?.lowMemory,
              ),
            ) ==
            true;
    final enabled =
        active &&
        mode != GlassMode.off &&
        ui.ImageFilter.isShaderFilterSupported &&
        !lowMemory;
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
