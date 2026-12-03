import 'package:accounting/design_system/components.dart';
import 'package:accounting/design_system/ledger_dialog.dart';
import 'package:accounting/design_system/motion_section.dart';
import 'package:accounting/design_system/tokens.dart';
import 'package:accounting/features/backup/application/backup_actions.dart';
import 'package:accounting/features/backup/data/ledger_backups.dart';
import 'package:accounting/features/backup/presentation/backup_page.dart';
import 'package:accounting/features/ledger/application/extension_actions.dart';
import 'package:accounting/features/ledger/domain/ledger.dart';
import 'package:accounting/features/ledger/presentation/ledger_format.dart';
import 'package:accounting/features/ledger/presentation/ledger_pages.dart';
import 'package:accounting/design_system/ledger_glyphs.dart';
import 'package:accounting/design_system/settings_controls.dart';
import 'package:accounting/features/sync/application/cloud_settings.dart';
import 'package:accounting/features/sync/application/cloud_tasks.dart';
import 'package:accounting/features/sync/data/cloud_backups.dart';
import 'package:accounting/features/sync/data/dav_client.dart';
import 'package:accounting/features/sync/data/sync_ledger.dart';
import 'package:accounting/features/sync/domain/cloud_profile.dart';
import 'package:accounting/features/sync/presentation/cloud_feedback.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:go_router/go_router.dart';

enum _CloudActivity { settings, probe, backup, sync, restore, browse }

class CloudPage extends ConsumerStatefulWidget {
  const CloudPage({super.key});

  @override
  ConsumerState<CloudPage> createState() => _CloudPageState();
}

class _CloudPageState extends ConsumerState<CloudPage> {
  String? _message;
  DavProblem? _failure;
  _CloudActivity? _activity;
  bool _editing = false;
  bool get _busy => _activity != null || _editing;

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    return PopScope<bool>(
      canPop: _activity == null,
      child: LedgerScroll(
        heading: PageHeading(
          title: strings.cloudHeading,
          compact: true,
          onBack: () {
            if (!_busy) ledgerBack(context);
          },
        ),
        children: [
          LedgerResult(
            value: ref.watch(cloudSettingsProvider),
            retry: () => ref.invalidate(cloudSettingsProvider),
            builder: _content,
          ),
        ],
      ),
    );
  }

  Widget _content(CloudProfile? profile) {
    final strings = context.strings;
    final colors = context.tones;
    final snapshot = ref.watch(cloudRunsProvider).value;
    final runs = snapshot?.runs ?? const <CloudRun>[];
    final lastBackup = _lastSuccess(runs, CloudTask.backup);
    final lastSync = _lastSuccess(runs, CloudTask.sync);
    final probe = ref.watch(cloudCheckProvider);
    final checked =
        profile != null &&
        probe != null &&
        profile.sameConnection(probe.profile);
    final checkFailure = checked ? probe.failure : null;
    final previousFailure = runs.firstOrNull;
    final latestIssue =
        previousFailure == null ||
            previousFailure.result == 'success' ||
            (checked && !previousFailure.at.isAfter(probe.at))
        ? null
        : DavProblem.values.byName(previousFailure.result);
    final problem = _failure ?? checkFailure ?? latestIssue;
    final active = switch (_activity) {
      _CloudActivity.probe => strings.cloudTesting,
      _CloudActivity.backup => strings.cloudBackingUp,
      _CloudActivity.sync => strings.cloudSyncing,
      _CloudActivity.restore => strings.cloudRestoring,
      _CloudActivity.settings => strings.cloudSaving,
      _CloudActivity.browse => strings.pleaseWait,
      null => snapshot?.syncing == true ? strings.cloudSyncing : null,
    };
    final connectionFailure = switch (problem) {
      DavProblem.authorization ||
      DavProblem.permission ||
      DavProblem.offline ||
      DavProblem.protocol => true,
      _ => false,
    };
    final title =
        active ??
        (profile == null
            ? strings.cloudUnconfigured
            : connectionFailure
            ? strings.cloudConnectionFailed
            : problem != null
            ? strings.cloudTaskFailed
            : checked
            ? strings.cloudConnected
            : strings.cloudConfigured);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeading(strings.cloudConnection),
        LedgerPanel(
          elasticStrength: LedgerMotion.compactCardStrength,
          elasticDrag: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                liveRegion: true,
                child: LedgerMotionSwap(
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(
                    title,
                    key: ValueKey(title),
                    style: LedgerType.section(
                      problem != null && active == null
                          ? colors.warm
                          : colors.ink,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: LedgerSpace.xs),
              if (profile == null)
                Text(
                  strings.cloudConnectHint,
                  style: LedgerType.body(colors.muted),
                )
              else ...[
                Text(
                  '${profile.endpoint.authority} · ${profile.space} · '
                  '${profile.encrypted ? strings.backupEncrypted : strings.plainBackup}',
                  style: LedgerType.body(colors.muted),
                ),
                DetailValue(
                  strings.cloudLastBackup,
                  lastBackup ?? strings.cloudNoSuccess,
                  animateValue: true,
                ),
                const LedgerRule(),
                DetailValue(
                  strings.cloudLastSync,
                  lastSync ?? strings.cloudNoSuccess,
                  animateValue: true,
                ),
              ],
              const SizedBox(height: LedgerSpace.xs),
              LedgerStatus(
                active != null
                    ? null
                    : _message ??
                          (problem == null
                              ? null
                              : cloudProblem(strings, problem)),
                style: LedgerType.label(
                  problem == null ? colors.ink : colors.warm,
                ),
              ),
              LedgerOption(
                title: strings.cloudSetup,
                glyph: LedgerGlyphs.cloud,
                onPressed: _busy ? null : _edit,
              ),
              if (profile != null)
                LedgerButton(
                  label: connectionFailure ? strings.retry : strings.cloudProbe,
                  onPressed: _busy
                      ? null
                      : () => _run(_CloudActivity.probe, () => _probe(profile)),
                ),
            ],
          ),
        ),
        LedgerSettingsGroup(strings.cloudBackupSection, [
          _description(strings.cloudBackupDescription),
          _action(strings.cloudUpload, profile, _CloudActivity.backup, _backup),
          LedgerOption(
            title: strings.restoreBackup,
            subtitle: strings.cloudRestoreHint,
            glyph: LedgerGlyphs.archive,
            disabled: _busy || profile == null,
            onPressed: _busy || profile == null
                ? null
                : () => _run(
                    _CloudActivity.browse,
                    () => _history(profile, restore: true),
                  ),
          ),
          LedgerOption(
            title: strings.cloudHistory,
            glyph: LedgerGlyphs.calendar,
            disabled: _busy || profile == null,
            onPressed: _busy || profile == null
                ? null
                : () => _run(_CloudActivity.browse, () => _history(profile)),
          ),
        ]),
        LedgerSettingsGroup(strings.cloudSyncSection, [
          _description(strings.cloudSyncDescription),
          _action(strings.cloudSyncNow, profile, _CloudActivity.sync, _sync),
          LedgerOption(
            title: strings.cloudConflicts,
            glyph: LedgerGlyphs.transfer,
            disabled: _busy || profile == null,
            onPressed: _busy || profile == null
                ? null
                : () => _run(_CloudActivity.browse, () => _conflicts(profile)),
          ),
          LedgerOption(
            title: strings.cloudLog,
            subtitle: strings.cloudRecentRuns,
            glyph: LedgerGlyphs.info,
            disabled: _busy || profile == null,
            onPressed: _busy || profile == null
                ? null
                : () => _run(_CloudActivity.browse, () => _logs(profile)),
          ),
        ]),
        LedgerSettingsGroup(strings.cloudPreferences, [
          LedgerSwitch(
            strings.cloudAutoBackup,
            value: profile?.autoBackup ?? false,
            onChanged: _preference(
              profile,
              (current, next) => current.withPreferences(autoBackup: next),
            ),
          ),
          LedgerSwitch(
            strings.cloudAutoSync,
            value: profile?.autoSync ?? false,
            onChanged: _preference(
              profile,
              (current, next) => current.withPreferences(autoSync: next),
            ),
          ),
          LedgerSwitch(
            strings.cloudWifi,
            value: profile?.wifiOnly ?? true,
            onChanged: _preference(
              profile,
              (current, next) => current.withPreferences(wifiOnly: next),
            ),
          ),
          _description(strings.cloudWifiScope),
          LedgerSwitch(
            strings.cloudAttach,
            value: profile?.attachments ?? false,
            onChanged: _preference(
              profile,
              (current, next) => current.withPreferences(attachments: next),
            ),
          ),
        ]),
        if (profile != null)
          LedgerButton(
            label: strings.cloudForget,
            danger: true,
            onPressed: _busy
                ? null
                : () => _run(_CloudActivity.settings, _forget),
          ),
      ],
    );
  }

  Widget _description(String text) => Padding(
    padding: const EdgeInsets.symmetric(vertical: LedgerSpace.sm),
    child: Text(text, style: LedgerType.label(context.tones.muted)),
  );

  Widget _action(
    String label,
    CloudProfile? profile,
    _CloudActivity activity,
    Future<void> Function(CloudProfile) action,
  ) => Padding(
    padding: const EdgeInsets.symmetric(vertical: LedgerSpace.xs),
    child: LedgerButton(
      label: label,
      onPressed: _busy || profile == null
          ? null
          : () => _run(activity, () => action(profile)),
    ),
  );

  String? _lastSuccess(List<CloudRun> runs, CloudTask task) {
    for (final run in runs) {
      if (run.action == task.name && run.result == 'success') {
        return _runTime(run.at);
      }
    }
    return null;
  }

  String _runTime(DateTime at) =>
      '${ledgerDate(at)} · ${at.hour.toString().padLeft(2, '0')}:${at.minute.toString().padLeft(2, '0')}';

  ValueChanged<bool>? _preference(
    CloudProfile? profile,
    CloudProfile Function(CloudProfile, bool) update,
  ) {
    if (profile == null || _busy) return null;
    return (next) => _run(_CloudActivity.settings, () async {
      final strings = context.strings;
      await ref
          .read(cloudSettingsProvider.notifier)
          .save(update(profile, next));
      _report(strings.savedChanges);
    });
  }

  Future<CloudTasks> _tasks(CloudProfile profile) =>
      ref.read(cloudTasksProvider)(profile);

  Future<void> _edit() async {
    if (_busy) return;
    setState(() => _editing = true);
    final saved = await context.push<bool>('/webdav/connection');
    if (!mounted) return;
    setState(() {
      _editing = false;
      if (saved == true) {
        _failure = null;
        _message = context.strings.cloudProfileSaved;
      }
    });
  }

  Future<void> _forget() async {
    final strings = context.strings;
    if (!await confirmLedgerAction(
          context,
          strings.cloudForgetHint,
          strings.cloudForget,
          danger: true,
        ) ||
        !mounted) {
      return;
    }
    await ref.read(cloudSettingsProvider.notifier).save(null);
  }

  Future<void> _probe(CloudProfile profile) async {
    final strings = context.strings;
    try {
      final result = await ref.read(cloudProbeProvider)(profile);
      if (!mounted) return;
      ref.read(cloudCheckProvider.notifier).record(profile);
      _report(cloudCapabilities(strings, result));
    } catch (error) {
      if (mounted) {
        ref
            .read(cloudCheckProvider.notifier)
            .record(profile, failure: problemFor(error));
      }
      rethrow;
    }
  }

  Future<void> _backup(CloudProfile profile) async {
    final strings = context.strings;
    try {
      await (await _tasks(profile)).backup();
      if (mounted) ref.read(cloudCheckProvider.notifier).record(profile);
      _report(strings.cloudBackupDone);
    } finally {
      if (mounted) await ref.read(extensionActionsProvider).runRecurring();
    }
  }

  Future<void> _history(CloudProfile profile, {bool restore = false}) async {
    final strings = context.strings;
    final tasks = await _tasks(profile);
    CloudBackups backups(DavClient dav) =>
        CloudBackups(dav, LedgerBackups(tasks.directory, tasks.db));
    final history = await tasks.connect((dav) => backups(dav).history());
    if (!mounted) return;
    if (history.isEmpty) {
      _report(strings.cloudNoRecords);
      return;
    }
    final selected = await selectLedgerOption(
      context,
      restore ? strings.restoreBackup : strings.cloudHistory,
      history.map(
        (archive) => (
          archive,
          '${_runTime(archive.createdAt)} · ${archive.encrypted ? strings.backupEncrypted : strings.plainBackup}',
        ),
      ),
    );
    if (selected == null || !mounted) return;
    if (!restore &&
        !await confirmLedgerAction(
          context,
          '${_runTime(selected.createdAt)} · ${selected.encrypted ? strings.backupEncrypted : strings.plainBackup}',
          strings.restoreBackup,
        )) {
      return;
    }
    if (!mounted) return;
    final password = selected.encrypted
        ? await backupRecoveryInput(context)
        : null;
    if (!mounted || (selected.encrypted && password == null)) return;
    if (!await confirmLedgerAction(
          context,
          strings.cloudRestorePrompt,
          strings.restoreBackup,
          danger: true,
        ) ||
        !mounted) {
      return;
    }
    setState(() => _activity = _CloudActivity.restore);
    await tasks.connect(
      (dav) => backups(dav).restore(selected, password: password),
    );
    _refreshLedger();
    _report(strings.restoreComplete);
  }

  Future<void> _sync(CloudProfile profile) async {
    final strings = context.strings;
    try {
      final report = await (await _tasks(profile)).sync();
      if (mounted) ref.read(cloudCheckProvider.notifier).record(profile);
      _report(
        [
          strings.cloudSyncDone,
          '${strings.cloudReceived} · ${report.downloaded}',
          '${strings.cloudSent} · ${report.uploaded}',
          if (report.waiting > 0) '${strings.cloudQueued} · ${report.waiting}',
          if (report.more) strings.cloudMore,
        ].join('\n'),
      );
    } finally {
      _refreshLedger();
      if (mounted) await ref.read(extensionActionsProvider).runRecurring();
    }
  }

  Future<void> _conflicts(CloudProfile profile) async {
    final strings = context.strings;
    final ledger = (await _tasks(profile)).ledger;
    final conflicts = await ledger.conflicts();
    if (!mounted) return;
    if (conflicts.isEmpty) {
      _report(strings.cloudNoRecords);
      return;
    }
    final conflict = await selectLedgerOption(
      context,
      strings.cloudConflicts,
      conflicts.map((item) => (item, _version(context, item.incoming))),
    );
    if (mounted && conflict != null) await _resolve(ledger, conflict);
  }

  Future<void> _resolve(SyncLedger ledger, CloudConflict item) async {
    final strings = context.strings;
    final current = item.current;
    if (current == null) {
      _report(strings.cloudMissingCurrent);
      return;
    }
    final details = await ledger.compare(item);
    if (!mounted) return;
    final chooseIncoming = await showLedgerDialog<bool>(
      context,
      title: strings.cloudConflicts,
      body: (dialog) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(strings.cloudConflictHelp),
          SectionHeading(strings.cloudLocalVersion),
          ..._versionDetails(dialog, current, details.current),
          SectionHeading(strings.cloudIncomingVersion),
          ..._versionDetails(dialog, item.incoming, details.incoming),
          LedgerButton(
            label: strings.cloudKeepLocal,
            onPressed: () => Navigator.of(dialog).pop(false),
          ),
          LedgerButton(
            label: strings.cloudUseIncoming,
            onPressed: () => Navigator.of(dialog).pop(true),
          ),
        ],
      ),
    );
    if (chooseIncoming == null || !mounted) return;
    try {
      await ledger.resolve(
        item.operationId,
        expectedVersion: current.version,
        useIncoming: chooseIncoming,
      );
    } on LedgerException catch (error) {
      _report(ledgerProblem(strings, error));
      return;
    }
    _refreshLedger();
    _report(strings.cloudOk);
  }

  String _version(BuildContext context, LedgerTransaction entry) {
    final strings = context.strings;
    final amount = entry.plan.postings.firstOrNull;
    return [
      ledgerDate(entry.occurredAt),
      ledgerKind(strings, entry.plan.kind),
      if (amount != null)
        visibleLedgerMoney(
          context,
          amount.currency,
          BigInt.from(amount.minor.abs()),
          strings.localeName,
        ),
      entry.deletedAt == null ? strings.cloudActive : strings.cloudDeleted,
      if (entry.memo?.isNotEmpty ?? false) entry.memo!,
    ].join(' · ');
  }

  List<Widget> _versionDetails(
    BuildContext context,
    LedgerTransaction entry,
    SyncVersionDetails? details,
  ) {
    final strings = context.strings;
    final plan = entry.plan;
    final accounts = plan.postings.where((row) => row.accountId != null);
    final currency = accounts.firstOrNull?.currency;
    return [
      Text(_version(context, entry)),
      for (final (index, account) in accounts.indexed)
        DetailValue(
          plan.kind == TransactionKind.transfer
              ? index == 0
                    ? strings.fromAccount
                    : strings.toAccount
              : strings.wallet,
          '${details?.accounts[account.accountId] ?? strings.entryMissing} · '
          '${visibleLedgerMoney(context, account.currency, BigInt.from(account.minor).abs(), strings.localeName)}',
          monetary: true,
        ),
      if (currency != null)
        for (final allocation in plan.allocations)
          DetailValue(
            details?.categories[allocation.categoryId] ?? strings.category,
            visibleLedgerMoney(
              context,
              currency,
              BigInt.from(allocation.minor),
              strings.localeName,
            ),
            monetary: true,
          ),
      if (details != null) ...[
        DetailValue(
          strings.tagsLabel,
          details.tags.isEmpty ? '—' : details.tags.join(' · '),
        ),
        if (plan.kind == TransactionKind.expense &&
            details.reimbursement != null)
          DetailValue(
            strings.reimbursements,
            details.reimbursement!
                ? strings.cloudReimbursementMarked
                : strings.cloudReimbursementUnmarked,
          ),
      ],
    ];
  }

  Future<void> _logs(CloudProfile profile) async {
    final strings = context.strings;
    final log = await (await _tasks(profile)).log();
    if (!mounted) return;
    await showLedgerDialog<void>(
      context,
      title: strings.cloudLog,
      body: (dialog) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (log.isEmpty) Text(strings.cloudNoRecords),
          for (final item in log)
            DetailValue(
              '${_runTime(item.at)} · ${item.action == CloudTask.backup.name ? strings.cloudUpload : strings.cloudSyncNow}',
              item.result == 'success'
                  ? strings.cloudOk
                  : cloudProblem(
                      strings,
                      DavProblem.values.byName(item.result),
                    ),
            ),
        ],
      ),
    );
  }

  void _refreshLedger() {
    if (!mounted) return;
    refreshReplacedLedger(ref);
    ref.read(extensionRevisionProvider.notifier).changed();
  }

  void _report(String text) {
    if (mounted) setState(() => _message = text);
  }

  Future<void> _run(
    _CloudActivity activity,
    Future<void> Function() action,
  ) async {
    if (_busy) return;
    final strings = context.strings;
    setState(() {
      _activity = activity;
      _message = null;
      _failure = null;
    });
    try {
      await action();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        if (activity == _CloudActivity.settings) {
          _message = strings.cloudSaveFailed;
        } else {
          _failure = problemFor(error);
          _message = cloudProblem(strings, _failure!);
        }
      });
    } finally {
      if (mounted) {
        ref.invalidate(cloudRunsProvider);
        setState(() => _activity = null);
      }
    }
  }
}
