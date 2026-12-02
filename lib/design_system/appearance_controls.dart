import 'package:accounting/app/theme/visual_settings.dart';
import 'package:accounting/design_system/components.dart';
import 'package:accounting/design_system/ledger_dialog.dart';
import 'package:accounting/design_system/ledger_glyphs.dart';
import 'package:accounting/design_system/motion_section.dart';
import 'package:accounting/design_system/tokens.dart';
import 'package:accounting/features/ledger/data/drift_ledger_repository.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

class AppearanceControls extends ConsumerStatefulWidget {
  const AppearanceControls({super.key, this.catalog});

  final LedgerCatalog? catalog;

  @override
  ConsumerState<AppearanceControls> createState() => _AppearanceControlsState();
}

class _AppearanceControlsState extends ConsumerState<AppearanceControls> {
  String? _error;

  Future<void> _apply(Future<void> update) async {
    if (_error != null) setState(() => _error = null);
    try {
      await update;
    } catch (_) {
      if (mounted) {
        setState(() => _error = context.strings.preferenceSaveFailed);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(visualSettingsProvider);
    final device = ref.watch(deviceAppearanceProvider).value;
    final controller = ref.read(visualSettingsProvider.notifier);
    final strings = context.strings;
    final colors = context.tones;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        LedgerStatus(_error, style: LedgerType.label(colors.warm)),
        Text(strings.theme, style: LedgerType.label(colors.muted)),
        const SizedBox(height: LedgerSpace.xs),
        LedgerSegments<Appearance>(
          values: [
            (Appearance.system, strings.system),
            (Appearance.light, strings.light),
            (Appearance.dark, strings.dark),
          ],
          value: settings.appearance,
          onChanged: (value) => _apply(controller.configure(appearance: value)),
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
          onChanged: (value) => _apply(controller.configure(glass: value)),
        ),
        const SizedBox(height: LedgerSpace.xs),
        _AppearanceSwitch(
          title: strings.dynamicColor,
          subtitle: device?.accent == null
              ? strings.systemAccentUnavailable
              : null,
          enabled: device?.accent != null,
          value: settings.dynamicColor,
          onChanged: (value) =>
              _apply(controller.configure(dynamicColor: value)),
        ),
        const LedgerRule(),
        _AppearanceSwitch(
          title: strings.reduceMotion,
          value: settings.reduceMotion,
          onChanged: (value) =>
              _apply(controller.configure(reduceMotion: value)),
        ),
        if (widget.catalog case final catalog?) ...[
          const LedgerRule(),
          LedgerOption(
            title: strings.customThemeColor,
            glyph: LedgerGlyphs.glass,
            subtitle:
                '#${(settings.color & 0xffffff).toRadixString(16).padLeft(6, '0').toUpperCase()}',
            onPressed: () async {
              final text = await askLedgerText(
                context,
                strings.themeColorInput,
                (settings.color & 0xffffff).toRadixString(16).padLeft(6, '0'),
              );
              if (!mounted || text == null) return;
              final rgb = text.trim().replaceFirst('#', '');
              if (!RegExp(r'^[0-9a-fA-F]{6}$').hasMatch(rgb)) {
                setState(() => _error = strings.themeColorInvalid);
                return;
              }
              await _apply(
                controller.configure(
                  color: 0xff000000 | int.parse(rgb, radix: 16),
                  dynamicColor: false,
                ),
              );
            },
          ),
          const LedgerRule(),
          _AppearanceSwitch(
            title: strings.hapticFeedback,
            value: settings.haptics,
            onChanged: (value) => _apply(controller.configure(haptics: value)),
          ),
          const LedgerRule(),
          LedgerOption(
            title: strings.appLanguage,
            glyph: LedgerGlyphs.book,
            subtitle: switch (settings.language) {
              LedgerLanguage.system => strings.system,
              LedgerLanguage.chinese => '简体中文',
              LedgerLanguage.english => 'English',
            },
            onPressed: () async {
              final language = await selectLedgerOption(
                context,
                strings.appLanguage,
                [
                  (LedgerLanguage.system, strings.system),
                  (LedgerLanguage.chinese, '简体中文'),
                  (LedgerLanguage.english, 'English'),
                ],
              );
              if (mounted && language != null) {
                await _apply(controller.configure(language: language));
              }
            },
          ),
          const LedgerRule(),
          LedgerOption(
            title: strings.defaultWallet,
            glyph: LedgerGlyphs.wallet,
            subtitle: _walletName(catalog, settings),
            onPressed: () async {
              final account = await selectLedgerOption(
                context,
                strings.defaultWallet,
                [
                  ('', strings.automatic),
                  for (final wallet in catalog.walletProfiles.values)
                    if (!wallet.archived)
                      (wallet.account.id, wallet.account.name),
                ],
              );
              if (!mounted || account == null) return;
              final next = {...ref.read(visualSettingsProvider).accounts};
              if (account.isEmpty) {
                next.remove(catalog.book.id);
              } else {
                next[catalog.book.id] = account;
              }
              await _apply(controller.configure(accounts: next));
            },
          ),
        ],
      ],
    );
  }

  String _walletName(LedgerCatalog catalog, VisualSettings settings) {
    final wallet = catalog.walletProfiles[settings.accounts[catalog.book.id]];
    return wallet == null || wallet.archived
        ? context.strings.automatic
        : wallet.account.name;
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
            onChanged: enabled
                ? (next) {
                    LedgerMotion.haptic(context);
                    onChanged(next);
                  }
                : null,
            semanticLabel: title,
          ),
        ],
      ),
    );
  }
}
