import 'package:accounting/app/router/ledger_transition.dart';
import 'package:accounting/design_system/components.dart';
import 'package:accounting/design_system/ledger_glyphs.dart';
import 'package:accounting/design_system/motion_section.dart';
import 'package:accounting/design_system/tokens.dart';
import 'package:accounting/l10n/generated/app_localizations.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:prism_ui/icons/glyph_icon.dart';
import 'package:prism_ui/icons/glyphs.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

import '../application/update_controller.dart';
import '../domain/update_manifest.dart';
import '../infrastructure/update_download.dart';
import '../infrastructure/update_source.dart';

final updatePromptProvider = Provider((ref) => UpdatePrompt());

class UpdatePrompt {
  bool _visible = false;

  Future<void> show(BuildContext context, NavigatorState navigator) async {
    if (_visible) return;
    _visible = true;
    try {
      final route = LedgerPageRoute<void>(
        builder: (_) => const _UpdateSheet(),
        transitionDuration: LedgerMotion.duration(
          context,
          LedgerMotion.standard,
        ),
        reverseTransitionDuration: LedgerMotion.duration(
          context,
          LedgerMotion.quick,
        ),
        sheet: true,
        barrierLabel: context.strings.close,
      );
      await navigator.push<void>(route);
      await route.completed;
    } finally {
      _visible = false;
    }
  }
}

String updateOriginLabel(AppLocalizations strings, UpdateOrigin origin) =>
    switch (origin) {
      UpdateOrigin.automatic => strings.updateSourceAuto,
      UpdateOrigin.gitee => 'Gitee',
      UpdateOrigin.github => 'GitHub',
    };

String updatePhaseLabel(AppLocalizations s, UpdatePhase phase) =>
    switch (phase) {
      UpdatePhase.idle || UpdatePhase.checking => s.updateChecking,
      UpdatePhase.current => s.updateCurrent,
      UpdatePhase.available => s.updateAvailable,
      UpdatePhase.downloading => s.updateDownloading,
      UpdatePhase.verifying => s.updateVerifying,
      UpdatePhase.ready => s.updateReady,
      UpdatePhase.permission => s.updatePermission,
      UpdatePhase.installing => s.updateInstalling,
      UpdatePhase.confirmation => s.updateConfirmation,
      UpdatePhase.failed => s.updateFailed,
    };

String updateIssueLabel(AppLocalizations s, UpdateIssue issue) =>
    switch (issue) {
      UpdateIssue.unconfigured => s.updateUnconfigured,
      UpdateIssue.network => s.updateNetwork,
      UpdateIssue.unavailable => s.updateUnavailable,
      UpdateIssue.configuration => s.updateConfiguration,
      UpdateIssue.untrusted => s.updateUntrusted,
      UpdateIssue.incompatible => s.updateIncompatible,
      UpdateIssue.storage => s.updateStorage,
      UpdateIssue.integrity => s.updateIntegrity,
      UpdateIssue.package => s.updatePackage,
      UpdateIssue.signature => s.updateSignature,
      UpdateIssue.version => s.updateVersionIssue,
      UpdateIssue.permission => s.updatePermissionDenied,
      UpdateIssue.cancelled => s.updateCancelled,
      UpdateIssue.installer => s.updateInstallerFailed,
    };

class _UpdateSheet extends ConsumerStatefulWidget {
  const _UpdateSheet();

  @override
  ConsumerState<_UpdateSheet> createState() => _UpdateSheetState();
}

class _UpdateSheetState extends ConsumerState<_UpdateSheet> {
  bool _notes = true;
  String? _error;

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final state = ref.watch(updateControllerProvider);
    final controller = ref.read(updateControllerProvider.notifier);
    final identity = ref.watch(appIdentityProvider).value;
    final update = state.update;
    final required =
        update != null &&
        identity != null &&
        update.requiresUpdate(identity.build);
    final phase = state.phase;
    final issue = state.issue;
    final colors = context.tones;
    final locale = strings.localeName;

    void close() => Navigator.of(context).pop();
    Future<void> skip() async {
      try {
        await controller.skip(update!);
        if (context.mounted) close();
      } catch (_) {
        if (mounted) setState(() => _error = strings.updatePreferenceFailed);
      }
    }

    Future<void> later() async {
      try {
        await controller.later(update!);
        if (context.mounted) close();
      } catch (_) {
        if (mounted) setState(() => _error = strings.updatePreferenceFailed);
      }
    }

    final (primary, action) = switch (phase) {
      UpdatePhase.available => (strings.updateNow, controller.download),
      UpdatePhase.ready => (strings.updateInstall, controller.install),
      UpdatePhase.permission => (
        strings.updateSettings,
        controller.requestPermission,
      ),
      UpdatePhase.confirmation => (
        strings.updateConfirm,
        controller.confirmInstall,
      ),
      UpdatePhase.failed => (
        strings.retry,
        update == null
            ? controller.checkManually
            : controller.hasApk
            ? controller.install
            : controller.download,
      ),
      UpdatePhase.current => (strings.close, close),
      _ => (null, null),
    };

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(LedgerSpace.sm),
        child: Align(
          alignment: Alignment.bottomCenter,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: 460,
              maxHeight: MediaQuery.sizeOf(context).height * .81,
            ),
            child: ClipRRect(
              borderRadius: LedgerSpace.panel,
              child: prism.Surface(
                color: colors.surface,
                textStyle: LedgerType.body(colors.ink),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const LedgerSheetHandle(),
                    Flexible(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(
                          LedgerSpace.md,
                          LedgerSpace.xs,
                          LedgerSpace.md,
                          LedgerSpace.md,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Align(
                              child: LedgerMotionSwap(
                                child: Container(
                                  key: ValueKey(phase),
                                  width: 48,
                                  height: 48,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: issue == null
                                        ? colors.highlight
                                        : colors.warm.withValues(alpha: .15),
                                  ),
                                  child: Center(
                                    child: GlyphIcon(
                                      switch (phase) {
                                        UpdatePhase.ready ||
                                        UpdatePhase.current => Glyphs.check,
                                        UpdatePhase.downloading ||
                                        UpdatePhase.available =>
                                          LedgerGlyphs.inbox,
                                        _ => LedgerGlyphs.info,
                                      },
                                      size: 23,
                                      color: issue == null
                                          ? colors.accent
                                          : colors.warm,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: LedgerSpace.xs),
                            Semantics(
                              liveRegion: true,
                              header: true,
                              child: LedgerMotionSwap(
                                child: Text(
                                  updatePhaseLabel(strings, phase),
                                  key: ValueKey(phase),
                                  textAlign: TextAlign.center,
                                  style: LedgerType.title(colors.ink),
                                ),
                              ),
                            ),
                            if (update != null) ...[
                              const SizedBox(height: LedgerSpace.xs),
                              Text(
                                [
                                  if (identity != null &&
                                      identity.version == update.versionName)
                                    '${identity.version} (${identity.build}) → ${update.versionName} (${update.versionCode})'
                                  else if (identity != null)
                                    '${identity.version} → ${update.versionName}'
                                  else
                                    update.versionName,
                                  update.publishedAt
                                      .toLocal()
                                      .toIso8601String()
                                      .split('T')
                                      .first,
                                  if (update.bytes case final size?)
                                    _size(size, locale)
                                  else
                                    strings.updateUnknownSize,
                                  if (state.origin != UpdateOrigin.automatic)
                                    updateOriginLabel(strings, state.origin),
                                ].join(' · '),
                                textAlign: TextAlign.center,
                                style: LedgerType.label(colors.muted),
                              ),
                            ],
                            const SizedBox(height: LedgerSpace.sm),
                            LedgerSection(
                              child: switch (phase) {
                                UpdatePhase.available when update != null =>
                                  Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      if (required)
                                        Text(
                                          strings.updateRequired,
                                          style: LedgerType.label(colors.warm),
                                        ),
                                      LedgerOption(
                                        title: strings.updateNotes,
                                        glyph: LedgerGlyphs.book,
                                        expanded: _notes,
                                        onPressed: () =>
                                            setState(() => _notes = !_notes),
                                      ),
                                      LedgerSection(
                                        child: _notes
                                            ? Padding(
                                                padding: const EdgeInsets.only(
                                                  bottom: LedgerSpace.sm,
                                                ),
                                                child: Text(update.notes),
                                              )
                                            : null,
                                      ),
                                    ],
                                  ),
                                UpdatePhase.downloading => _DownloadMeter(
                                  state.progress,
                                ),
                                UpdatePhase.permission => Text(
                                  strings.updatePermissionHint,
                                ),
                                _ => null,
                              },
                            ),
                            LedgerStatus(
                              issue == null
                                  ? _error
                                  : updateIssueLabel(strings, issue),
                              style: LedgerType.body(colors.warm),
                            ),
                            if (primary != null) ...[
                              const SizedBox(height: LedgerSpace.xs),
                              LedgerMotionSwap(
                                child: SizedBox(
                                  key: ValueKey(primary),
                                  width: double.infinity,
                                  child: LedgerButton(
                                    label: primary,
                                    primary: true,
                                    onPressed: action,
                                  ),
                                ),
                              ),
                            ],
                            if (phase != UpdatePhase.current)
                              Wrap(
                                alignment: WrapAlignment.center,
                                spacing: LedgerSpace.xs,
                                children: [
                                  if (phase == UpdatePhase.available &&
                                      !required)
                                    LedgerButton(
                                      label: strings.updateSkip,
                                      onPressed: skip,
                                    ),
                                  if (state.transferActive)
                                    LedgerButton(
                                      label: strings.updateCancelDownload,
                                      onPressed: controller.cancelDownload,
                                    ),
                                  if (phase == UpdatePhase.confirmation)
                                    LedgerButton(
                                      label: strings.cancel,
                                      onPressed: controller.cancelInstall,
                                    ),
                                  LedgerButton(
                                    label: phase == UpdatePhase.available
                                        ? strings.updateLater
                                        : strings.close,
                                    onPressed: phase == UpdatePhase.available
                                        ? later
                                        : close,
                                  ),
                                ],
                              ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

String _size(num bytes, String locale) {
  final format = NumberFormat('0.#', locale);
  if (bytes >= 1048576) return '${format.format(bytes / 1048576)} MiB';
  if (bytes >= 1024) return '${format.format(bytes / 1024)} KiB';
  return '${format.format(bytes)} B';
}

class _DownloadMeter extends StatelessWidget {
  const _DownloadMeter(this.progress);
  final DownloadProgress? progress;

  @override
  Widget build(BuildContext context) {
    final colors = context.tones;
    final strings = context.strings;
    final locale = strings.localeName;
    final received = progress?.received ?? 0;
    final total = progress?.total;
    final speed = progress?.bytesPerSecond ?? 0;
    final remaining = total != null && speed > 0
        ? ((total - received) / speed).ceil()
        : null;
    final percent = total == null || total == 0
        ? null
        : NumberFormat.percentPattern(locale).format(received / total);
    final size = _size(received, locale);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          children: [
            LedgerMotionAmount(
              total == null ? size : '$size / ${_size(total, locale)}',
              style: LedgerType.body(colors.ink),
            ),
            Text(percent ?? strings.updateUnknownSize),
          ],
        ),
        const SizedBox(height: LedgerSpace.xs),
        if (percent != null)
          LedgerProgress(
            fraction: received / total!,
            label: strings.updateDownloading,
            value: percent,
            track: colors.highlight,
            fill: colors.accent,
          )
        else if (LedgerMotion.duration(context, LedgerMotion.standard) !=
            Duration.zero)
          Semantics(
            label: strings.updateDownloading,
            child: const prism.LinearProgressIndicator(),
          ),
        if (speed > 0)
          Padding(
            padding: const EdgeInsets.only(
              top: LedgerSpace.xs,
              bottom: LedgerSpace.xs,
            ),
            child: Text(
              [
                '${_size(speed, locale)}/s',
                if (remaining != null)
                  strings.updateTimeRemaining(
                    '${remaining ~/ 60}:${(remaining % 60).toString().padLeft(2, '0')}',
                  ),
              ].join(' · '),
              style: LedgerType.label(colors.muted),
            ),
          ),
      ],
    );
  }
}
