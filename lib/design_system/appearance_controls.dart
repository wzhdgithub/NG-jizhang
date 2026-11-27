import 'package:accounting/app/theme/visual_settings.dart';
import 'package:accounting/design_system/components.dart';
import 'package:accounting/design_system/tokens.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

class AppearanceControls extends ConsumerWidget {
  const AppearanceControls({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(visualSettingsProvider);
    final device = ref.watch(deviceAppearanceProvider).value;
    final controller = ref.read(visualSettingsProvider.notifier);
    final strings = context.strings;
    final colors = context.tones;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(strings.theme, style: LedgerType.label(colors.muted)),
        const SizedBox(height: LedgerSpace.xs),
        LedgerSegments<Appearance>(
          values: [
            (Appearance.system, strings.system),
            (Appearance.light, strings.light),
            (Appearance.dark, strings.dark),
          ],
          value: settings.appearance,
          onChanged: (value) => controller.configure(appearance: value),
        ),
        const SizedBox(height: LedgerSpace.md),
        Text(strings.glassQuality, style: LedgerType.label(colors.muted)),
        const SizedBox(height: LedgerSpace.xs),
        LedgerSegments<GlassMode>(
          values: [
            (GlassMode.automatic, strings.automatic),
            (GlassMode.standard, strings.standard),
            (GlassMode.ultra, strings.ultra),
            (GlassMode.off, strings.solid),
          ],
          value: settings.glass,
          onChanged: (value) => controller.configure(glass: value),
        ),
        const SizedBox(height: LedgerSpace.xs),
        _AppearanceSwitch(
          title: strings.dynamicColor,
          subtitle: device?.accent == null
              ? strings.systemAccentUnavailable
              : null,
          enabled: device?.accent != null,
          value: settings.dynamicColor,
          onChanged: (value) => controller.configure(dynamicColor: value),
        ),
        const LedgerRule(),
        _AppearanceSwitch(
          title: strings.reduceMotion,
          value: settings.reduceMotion,
          onChanged: (value) => controller.configure(reduceMotion: value),
        ),
      ],
    );
  }
}

class _AppearanceSwitch extends StatelessWidget {
  const _AppearanceSwitch({
    required this.title,
    required this.value,
    required this.onChanged,
    this.enabled = true,
    this.subtitle,
  });

  final String title;
  final String? subtitle;
  final bool value;
  final bool enabled;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = context.tones;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: LedgerSpace.xs),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: LedgerType.body(colors.ink)),
                if (subtitle != null)
                  Text(subtitle!, style: LedgerType.label(colors.muted)),
              ],
            ),
          ),
          const SizedBox(width: LedgerSpace.sm),
          prism.Switch(
            value: value,
            onChanged: enabled ? onChanged : null,
            semanticLabel: title,
          ),
        ],
      ),
    );
  }
}
