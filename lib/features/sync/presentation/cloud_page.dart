import 'package:accounting/app/bootstrap/ledger_storage.dart';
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
import 'package:accounting/features/security/application/privacy_controller.dart';
import 'package:accounting/features/sync/application/cloud_tasks.dart';
import 'package:accounting/features/sync/data/cloud_backups.dart';
import 'package:accounting/features/sync/data/dav_client.dart';
import 'package:accounting/features/sync/data/sync_ledger.dart';
import 'package:accounting/features/sync/domain/cloud_profile.dart';
import 'package:accounting/features/sync/presentation/cloud_configuration.dart';
import 'package:accounting/l10n/generated/app_localizations.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final _cloudProfile = FutureProvider(
  (ref) => loadCloudProfile(securityChannel),
);

class CloudPage extends ConsumerStatefulWidget {
  const CloudPage({super.key});

  @override
  ConsumerState<CloudPage> createState() => _CloudPageState();
}

class _CloudPageState extends ConsumerState<CloudPage> {
  String? _message;
  bool _busy = false;

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    return LedgerScroll(
      children: [
        PageHeading(
          title: strings.cloudHeading,
          onBack: () => ledgerBack(context),
        ),
        LedgerStatus(
          _busy ? strings.pleaseWait : _message,
          style: LedgerType.body(context.tones.ink),
        ),
        LedgerResult(
          value: ref.watch(_cloudProfile),
          retry: () => ref.invalidate(_cloudProfile),
          builder: (profile) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _button(strings.cloudSetup, () => _edit(profile)),
              LedgerSection(
                child: profile == null
                    ? null
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            '${profile.endpoint.host} · ${profile.space} · '
                            '${profile.encrypted ? strings.backupEncrypted : strings.plainBackup}',
                            style: LedgerType.label(context.tones.muted),
                          ),
                          _button(strings.cloudProbe, () => _probe(profile)),
                          SectionHeading(strings.dataCenter),
                          _button(strings.cloudUpload, () => _backup(profile)),
                          _button(
                            strings.cloudHistory,
                            () => _history(profile),
                          ),
                          SectionHeading(strings.cloudSyncSection),
                          _button(strings.cloudSyncNow, () => _sync(profile)),
                          _button(
                            strings.cloudConflicts,
                            () => _conflicts(profile),
                          ),
                          _button(strings.cloudLog, () => _logs(profile)),
                          _button(strings.cloudForget, _forget),
                        ],
                      ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _button(String label, Future<void> Function() action) => Padding(
    padding: const EdgeInsets.symmetric(vertical: LedgerSpace.xs),
    child: LedgerButton(
      label: label,
      onPressed: _busy ? null : () => _run(action),
    ),
  );

  Future<CloudTasks> _tasks(CloudProfile profile) async => CloudTasks(
    profile,
    ref.read(ledgerDatabaseProvider),
    await ref.read(privateDataDirectoryProvider.future),
    securityChannel,
  );

  Future<void> _edit(CloudProfile? old) async {
    final profile = await editCloudProfile(context, old);
    if (profile == null || !mounted) return;
    await writeCloudProfile(securityChannel, profile);
    if (!mounted) return;
    ref.invalidate(_cloudProfile);
    await ref.read(extensionActionsProvider).runRecurring();
  }

  Future<void> _forget() async {
    final strings = context.strings;
    if (!await confirmLedgerAction(
          context,
          strings.cloudForgetHint,
          strings.cloudForget,
        ) ||
        !mounted) {
      return;
    }
    await writeCloudProfile(securityChannel, null);
    if (!mounted) return;
    ref.invalidate(_cloudProfile);
    await ref.read(extensionActionsProvider).runRecurring();
  }

  Future<void> _probe(CloudProfile profile) async {
    final strings = context.strings;
    final capabilities = await (await _tasks(profile))
        .connect((dav) => dav.probe());
    String status(bool supported) =>
        supported ? strings.cloudSupported : strings.cloudUnavailable;
    _report(
      '${strings.cloudProbePassed}\n'
      'ETag · ${status(capabilities.etag)}\n'
      'If-None-Match · ${status(capabilities.conditional)}\n'
      'MOVE · ${status(capabilities.move)}',
    );
  }

  Future<void> _backup(CloudProfile profile) async {
    final strings = context.strings;
    try {
      await (await _tasks(profile)).backup();
      _report(strings.cloudBackupDone);
    } finally {
      if (mounted) await ref.read(extensionActionsProvider).runRecurring();
    }
  }

  Future<void> _history(CloudProfile profile) async {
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
      strings.cloudHistory,
      history.map(
        (archive) => (
          archive,
          '${ledgerDate(archive.createdAt)} · ${archive.encrypted ? strings.backupEncrypted : strings.plainBackup}',
        ),
      ),
    );
    if (selected == null || !mounted) return;
    final password = selected.encrypted
        ? await backupRecoveryInput(context)
        : null;
    if (!mounted || (selected.encrypted && password == null)) return;
    if (!await confirmLedgerAction(
          context,
          strings.cloudRestorePrompt,
          strings.restoreBackup,
        ) ||
        !mounted) {
      return;
    }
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
    _report(
      log.isEmpty
          ? strings.cloudNoRecords
          : log
                .map((item) {
                  final action = item.action == CloudTask.backup.name
                      ? strings.cloudUpload
                      : strings.cloudSyncNow;
                  final result = item.result == 'success'
                      ? strings.cloudOk
                      : cloudProblem(
                          strings,
                          DavProblem.values.byName(item.result),
                        );
                  return '${ledgerDate(item.at)} · $action · $result';
                })
                .join('\n'),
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

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    final strings = context.strings;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      await action();
    } catch (error) {
      _report(cloudProblem(strings, problemFor(error)));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }
}

String cloudProblem(AppLocalizations strings, DavProblem error) =>
    switch (error) {
      DavProblem.authorization => strings.cloudAuthorization,
      DavProblem.permission => strings.cloudPermission,
      DavProblem.limit => strings.cloudLimit,
      DavProblem.offline => strings.cloudOffline,
      DavProblem.protocol => strings.cloudProtocol,
      DavProblem.damaged => strings.cloudDamaged,
      DavProblem.wifi => strings.cloudWifiOnly,
      DavProblem.busy => strings.cloudBusy,
    };
