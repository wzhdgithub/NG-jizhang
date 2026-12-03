import 'package:accounting/app/theme/visual_settings.dart';
import 'package:accounting/design_system/components.dart';
import 'package:accounting/design_system/ledger_dialog.dart';
import 'package:accounting/design_system/ledger_glyphs.dart';
import 'package:accounting/design_system/tokens.dart';
import 'package:accounting/features/ledger/presentation/ledger_pages.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

final _identityProvider = FutureProvider.autoDispose((ref) async {
  final info = await appearanceChannel.invokeMapMethod<String, Object?>(
    'appInfo',
  );
  if (info == null) throw StateError('Application metadata unavailable');
  return (
    version: info['version'] as String,
    build: info['build'] as int,
    package: info['package'] as String,
    minimumSdk: info['minimumSdk'] as int,
  );
});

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

class AboutPage extends ConsumerWidget {
  const AboutPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.strings;
    return LedgerScroll(
      heading: PageHeading(
        title: strings.aboutApp,
        compact: true,
        onBack: () => ledgerBack(context),
      ),
      children: [
        LedgerResult(
          value: ref.watch(_identityProvider),
          retry: () => ref.invalidate(_identityProvider),
          builder: (info) => Column(
            children: [
              _AboutField(
                strings.installedVersion,
                '${info.version} (${info.build})',
              ),
              _AboutField(strings.packageName, info.package),
              _AboutField(strings.minimumApi, '${info.minimumSdk}'),
            ],
          ),
        ),
        const LedgerRule(),
        LedgerOption(
          title: strings.openSourceLicenses,
          glyph: LedgerGlyphs.book,
          onPressed: () => context.push('/licenses'),
        ),
        const LedgerRule(),
        SectionHeading(strings.appUpdates),
        Text(
          strings.updateInstructions,
          style: LedgerType.body(context.tones.muted),
        ),
      ],
    );
  }
}

class _AboutField extends StatelessWidget {
  const _AboutField(this.label, this.value);
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: LedgerSpace.sm),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Text(label, style: LedgerType.label(context.tones.muted)),
        ),
        const SizedBox(width: LedgerSpace.xs),
        Expanded(child: Text(value, textAlign: TextAlign.end)),
      ],
    ),
  );
}

class AppLicensesPage extends ConsumerWidget {
  const AppLicensesPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => LedgerScroll.slivers(
    heading: PageHeading(
      title: context.strings.openSourceLicenses,
      compact: true,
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
