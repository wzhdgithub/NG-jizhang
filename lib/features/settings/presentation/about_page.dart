import 'dart:async';

import 'package:accounting/app/theme/visual_settings.dart';
import 'package:accounting/design_system/components.dart';
import 'package:accounting/design_system/elastic_card.dart';
import 'package:accounting/design_system/ledger_dialog.dart';
import 'package:accounting/design_system/ledger_glyphs.dart';
import 'package:accounting/design_system/motion_section.dart';
import 'package:accounting/design_system/settings_controls.dart';
import 'package:accounting/design_system/tokens.dart';
import 'package:accounting/features/ledger/presentation/ledger_pages.dart';
import 'package:accounting/features/updates/application/update_controller.dart';
import 'package:accounting/features/updates/infrastructure/android_update.dart';
import 'package:accounting/features/updates/infrastructure/update_source.dart';
import 'package:accounting/features/updates/presentation/update_sheet.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

class AboutPage extends ConsumerStatefulWidget {
  const AboutPage({super.key});

  @override
  ConsumerState<AboutPage> createState() => _AboutPageState();
}

class _AboutPageState extends ConsumerState<AboutPage> {
  bool _details = false;
  String? _status;

  Future<void> _report(
    Future<void> Function() action,
    String failure, {
    String? success,
  }) async {
    try {
      await action();
      if (mounted) setState(() => _status = success);
    } catch (_) {
      if (mounted) setState(() => _status = failure);
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final identity = ref.watch(appIdentityProvider);
    final state = ref.watch(updateControllerProvider);
    final controller = ref.read(updateControllerProvider.notifier);
    final platform = ref.read(androidUpdateProvider);
    final info = identity.value;
    final fields = info == null
        ? null
        : [
            (strings.installedVersion, info.version),
            (strings.aboutBuild, '${info.build}'),
            (strings.packageName, info.package),
            (strings.minimumApi, '${info.minimumSdk}'),
          ];

    void check() {
      final navigator = Navigator.of(context, rootNavigator: true);
      unawaited(ref.read(updatePromptProvider).show(context, navigator));
      if (state.update == null ||
          state.phase == UpdatePhase.available ||
          state.phase == UpdatePhase.ready) {
        unawaited(controller.checkManually());
      }
    }

    return LedgerScroll(
      heading: PageHeading(
        title: strings.aboutApp,
        onBack: () => ledgerBack(context),
      ),
      children: [
        LedgerResult(
          value: identity,
          retry: () => ref.invalidate(appIdentityProvider),
          builder: (info) => LedgerReveal(child: _Brand(info)),
        ),
        const SizedBox(height: LedgerSpace.lg),
        LedgerActionGroup(
          children: [
            LedgerOption(
              title: strings.updateCheck,
              subtitle: state.phase == UpdatePhase.idle
                  ? info?.version
                  : updatePhaseLabel(strings, state.phase),
              glyph: LedgerGlyphs.inbox,
              onPressed: check,
            ),
            LedgerSwitch(
              strings.updateAutomatic,
              subtitle: strings.updateAutomaticHint,
              value: state.auto,
              onChanged: (enabled) => _report(
                () => controller.setAuto(enabled),
                strings.updatePreferenceFailed,
              ),
            ),
            LedgerOption(
              title: strings.updateSource,
              subtitle: updateOriginLabel(strings, state.preferred),
              glyph: LedgerGlyphs.inbox,
              onPressed: state.transferActive || state.installationActive
                  ? null
                  : () async {
                      final choice = await selectLedgerOption(
                        context,
                        strings.updateSource,
                        [
                          for (final source in UpdateOrigin.values)
                            (source, updateOriginLabel(strings, source)),
                        ],
                        isSelected: (source) => state.preferred == source,
                      );
                      if (choice != null && mounted) {
                        await _report(
                          () => controller.selectSource(choice),
                          strings.updatePreferenceFailed,
                        );
                      }
                    },
            ),
            LedgerSwitch(
              strings.updateWifiDownload,
              subtitle: strings.updateWifiDownloadHint,
              value: state.wifiDownload,
              onChanged: state.auto
                  ? (enabled) => _report(
                      () => controller.setWifiDownload(enabled),
                      strings.updatePreferenceFailed,
                    )
                  : null,
            ),
          ],
        ),
        const SizedBox(height: LedgerSpace.md),
        SectionHeading(strings.aboutSupport),
        LedgerActionGroup(
          children: [
            LedgerOption(
              title: strings.aboutHomepage,
              glyph: LedgerGlyphs.home,
              onPressed: () => _report(
                () => platform.openLink(projectHome),
                strings.aboutExternalFailed,
              ),
            ),
            LedgerOption(
              title: strings.aboutIssues,
              glyph: LedgerGlyphs.chat,
              onPressed: () => _report(
                () => platform.openLink(projectIssues),
                strings.aboutExternalFailed,
              ),
            ),
            LedgerOption(
              title: strings.openSourceLicenses,
              glyph: LedgerGlyphs.book,
              onPressed: () => context.push('/licenses'),
            ),
          ],
        ),
        const SizedBox(height: LedgerSpace.md),
        if (fields != null)
          LedgerActionGroup(
            children: [
              LedgerOption(
                title: strings.aboutDetails,
                glyph: LedgerGlyphs.info,
                expanded: _details,
                onPressed: () => setState(() => _details = !_details),
              ),
              LedgerSection(
                child: !_details
                    ? null
                    : Padding(
                        padding: const EdgeInsets.all(LedgerSpace.xs),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            for (final (label, value) in fields)
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: LedgerSpace.xxs,
                                ),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        label,
                                        style: LedgerType.label(
                                          context.tones.muted,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: LedgerSpace.xs),
                                    Flexible(
                                      child: Text(
                                        value,
                                        textAlign: TextAlign.end,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            LedgerButton(
                              label: strings.aboutCopy,
                              onPressed: () => _report(
                                () => Clipboard.setData(
                                  ClipboardData(
                                    text: [
                                      info!.name,
                                      for (final (label, value) in fields)
                                        '$label  $value',
                                    ].join('\n'),
                                  ),
                                ),
                                strings.aboutCopyFailed,
                                success: strings.aboutCopied,
                              ),
                            ),
                          ],
                        ),
                      ),
              ),
            ],
          ),
        LedgerStatus(_status),
      ],
    );
  }
}

class _Brand extends StatelessWidget {
  const _Brand(this.info);
  final AppIdentity info;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: LedgerSpace.lg),
    child: Column(
      children: [
        ElasticCard(
          strength: .65,
          holdToDrag: const Duration(milliseconds: 260),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(25),
            child: SizedBox.square(
              dimension: 94,
              child: OverflowBox(
                maxHeight: 116.6,
                maxWidth: 116.6,
                minHeight: 116.6,
                minWidth: 116.6,
                child: Transform.translate(
                  offset: const Offset(0, -.8),
                  child: Image.asset(
                    'assets/ng_logo.png',
                    excludeFromSemantics: true,
                    cacheWidth: 512,
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: LedgerSpace.sm),
        Text(
          info.name,
          textAlign: TextAlign.center,
          style: LedgerType.title(context.tones.ink),
        ),
        const SizedBox(height: LedgerSpace.xxs),
        Text(info.version, style: LedgerType.body(context.tones.muted)),
      ],
    ),
  );
}

final _licensesProvider = FutureProvider.autoDispose((ref) async {
  final byPackage = <String, List<String>>{};
  await for (final license in LicenseRegistry.licenses) {
    final body = license.paragraphs.map((item) => item.text).join('\n\n');
    for (final name in license.packages) {
      byPackage.putIfAbsent(name, () => []).add(body);
    }
  }
  final nativeEntries = await appearanceChannel.invokeMapMethod<String, String>(
    'bundledLicenses',
  );
  for (final entry in (nativeEntries ?? const <String, String>{}).entries) {
    byPackage.putIfAbsent(entry.key, () => []).add(entry.value);
  }
  return [
    for (final key in byPackage.keys.toList()..sort()) (key, byPackage[key]!),
  ];
});

class AppLicensesPage extends ConsumerWidget {
  const AppLicensesPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => LedgerScroll.slivers(
    heading: PageHeading(
      title: context.strings.openSourceLicenses,
      onBack: () => ledgerBack(context),
    ),
    slivers: [
      LedgerResult.sliver(
        value: ref.watch(_licensesProvider),
        retry: () => ref.invalidate(_licensesProvider),
        builder: (items) => SliverList.builder(
          itemCount: items.length,
          itemBuilder: (context, index) {
            final (name, licenses) = items[index];
            return LedgerOption(
              title: name,
              glyph: LedgerGlyphs.book,
              onPressed: () => showLedgerDialog<void>(
                context,
                title: name,
                body: (context) => Text(licenses.join('\n\n')),
              ),
            );
          },
        ),
      ),
    ],
  );
}
