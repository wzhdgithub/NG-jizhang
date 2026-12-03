import 'dart:io';

import 'package:accounting/app/bootstrap/ledger_storage.dart';
import 'package:accounting/core/security/backup_envelope.dart';
import 'package:accounting/design_system/components.dart';
import 'package:accounting/design_system/settings_controls.dart';
import 'package:accounting/design_system/ledger_dialog.dart';
import 'package:accounting/design_system/ledger_glyphs.dart';
import 'package:accounting/design_system/motion_section.dart';
import 'package:accounting/design_system/tokens.dart';
import 'package:accounting/features/backup/application/backup_actions.dart';
import 'package:accounting/features/backup/data/ledger_backups.dart';
import 'package:accounting/features/ledger/application/extension_actions.dart';
import 'package:accounting/features/ledger/presentation/ledger_format.dart';
import 'package:accounting/features/ledger/presentation/ledger_pages.dart';
import 'package:accounting/features/ledger/presentation/management_components.dart';
import 'package:accounting/features/security/application/privacy_controller.dart';
import 'package:accounting/features/sync/application/cloud_tasks.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class BackupPage extends ConsumerStatefulWidget {
  const BackupPage({super.key});

  @override
  ConsumerState<BackupPage> createState() => _BackupPageState();
}

class _BackupPageState extends ConsumerState<BackupPage> {
  String? _message;
  bool _busy = false;

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final history = ref.watch(backupHistoryProvider);
    final automatic =
        ref.watch(privacyControllerProvider).value?.automatic ?? false;
    final failed = ref.watch(recurringScheduleProblemProvider);
    return LedgerScroll(
      heading: PageHeading(
        title: strings.dataCenter,
        compact: true,
        onBack: () => ledgerBack(context),
      ),
      children: [
        LedgerStatus(
          _busy ? strings.pleaseWait : _message,
          style: LedgerType.body(context.tones.accent),
        ),
        LedgerButton(
          label: strings.newBackup,
          primary: true,
          onPressed: _busy ? null : _create,
        ),
        const SizedBox(height: LedgerSpace.xs),
        LedgerButton(
          label: strings.chooseBackup,
          onPressed: _busy ? null : _openRestore,
        ),
        const SizedBox(height: LedgerSpace.xs),
        LedgerSwitch(
          strings.autoBackup,
          value: automatic,
          onChanged: (enabled) {
            if (!_busy) _automatic(enabled);
          },
        ),
        Text(
          failed ? strings.recurringScheduleProblem : strings.autoBackupHint,
          style: LedgerType.label(context.tones.muted),
        ),
        SectionHeading(strings.backupHistory),
        LedgerResult(
          value: history,
          retry: () => ref.invalidate(backupHistoryProvider),
          builder: (items) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              LedgerStatus(items.isEmpty ? strings.backupNoHistory : null),
              for (final item in items)
                LedgerOption(
                  key: ValueKey(item.file.path),
                  title: ledgerDate(item.createdAt),
                  subtitle: [
                    switch (item.kind) {
                      'auto' => strings.backupAutomaticLabel,
                      'safety' => strings.backupSafetyLabel,
                      _ => strings.backupManualLabel,
                    },
                    item.encrypted
                        ? strings.backupEncrypted
                        : strings.plainBackup,
                  ].join(' · '),
                  glyph: LedgerGlyphs.book,
                  onPressed: _busy ? null : () => _historyAction(item),
                ),
            ],
          ),
        ),
        const SizedBox(height: LedgerSpace.md),
        LedgerButton(
          label: strings.verifyLedger,
          onPressed: _busy ? null : _verify,
        ),
        const SizedBox(height: LedgerSpace.xs),
        LedgerButton(
          label: strings.clearLedger,
          danger: true,
          onPressed: _busy ? null : _clear,
        ),
      ],
    );
  }

  Future<void> _create() => _perform(() async {
    final strings = context.strings;
    final choice = await chooseBackupProtection(context, strings.newBackup);
    if (!mounted || choice == null) return null;
    final backups = await ref.read(ledgerBackupsProvider.future);
    final file = await backups.create(password: choice.password);
    if (!mounted) return null;
    ref.invalidate(backupHistoryProvider);
    if (await confirmLedgerAction(
      context,
      strings.backupReady,
      strings.exportFile,
    )) {
      return await _export(file) ?? strings.backupReady;
    }
    return strings.backupReady;
  });

  Future<void> _historyAction(LocalBackup record) => _perform(() async {
    final strings = context.strings;
    final choice = await selectLedgerOption(
      context,
      ledgerDate(record.createdAt),
      [
        (0, strings.restoreBackup),
        (1, strings.exportFile),
        (2, strings.deleteBackup),
      ],
    );
    if (!mounted || choice == null) return null;
    if (choice == 0) return _restore(record.file);
    if (choice == 1) {
      return _export(record.file);
    } else if (await confirmLedgerAction(
          context,
          strings.deleteBackup,
          strings.apply,
          danger: true,
        ) &&
        mounted) {
      await (await ref.read(ledgerBackupsProvider.future)).delete(record);
      if (mounted) ref.invalidate(backupHistoryProvider);
    }
    return null;
  });

  Future<void> _openRestore() => _perform(() async {
    final file = await openBackupDocument();
    if (file == null) return null;
    try {
      return await _restore(file);
    } finally {
      await file.delete();
    }
  });

  Future<String?> _export(File file) async {
    final strings = context.strings;
    try {
      final saved = await saveLedgerDocument(
        file,
        file.uri.pathSegments.last,
        'application/octet-stream',
      );
      return saved ? strings.fileSaved : null;
    } catch (_) {
      return strings.fileSaveFailure;
    }
  }

  Future<String?> _restore(File file) async {
    if (!mounted) return null;
    final strings = context.strings;
    final encrypted = await encryptedBackup(file);
    if (!mounted) return null;
    final password = encrypted ? await backupRecoveryInput(context) : null;
    if ((encrypted && password == null) || !mounted) return null;
    if (!await confirmLedgerAction(
          context,
          strings.backupRestoreHint,
          strings.restoreBackup,
          danger: true,
        ) ||
        !mounted) {
      return null;
    }
    await (await ref.read(ledgerBackupsProvider.future))
        .restore(file, password: password);
    await _didReplaceLedger();
    return strings.restoreComplete;
  }

  Future<void> _automatic(bool enabled) => _perform(() async {
    final strings = context.strings;
    String? password;
    if (enabled) {
      final choice = await chooseBackupProtection(context, strings.autoBackup);
      if (choice == null) return null;
      password = choice.password;
    } else if (!await confirmLedgerAction(
      context,
      strings.disableAutoBackup,
      strings.apply,
    )) {
      return null;
    }
    if (!mounted) return null;
    await ref
        .read(privacyControllerProvider.notifier)
        .setAutomatic(enabled: enabled, password: password);
    if (mounted) await ref.read(extensionActionsProvider).runRecurring();
    return null;
  });

  Future<void> _verify() => _perform(() async {
    final strings = context.strings;
    final issues = await ref.read(ledgerRepositoryProvider).checkIntegrity();
    return issues.isEmpty
        ? strings.verifySuccess
        : '${strings.verifyFailure} ${issues.join(', ')}';
  });

  Future<void> _clear() => _perform(() async {
    final strings = context.strings;
    if (await loadCloudProfile(securityChannel) != null) {
      return strings.clearRequiresCloudDisconnect;
    }
    if (!mounted) return null;
    if (!await confirmLedgerAction(
          context,
          strings.clearLedgerHint,
          strings.clearLedger,
          danger: true,
        ) ||
        !mounted) {
      return null;
    }
    await (await ref.read(ledgerBackupsProvider.future)).clear();
    await _didReplaceLedger();
    return strings.clearedLedger;
  });

  Future<void> _didReplaceLedger() async {
    if (!mounted) return;
    refreshReplacedLedger(ref);
    ref.read(extensionRevisionProvider.notifier).changed();
    ref.invalidate(backupHistoryProvider);
    await ref.read(extensionActionsProvider).runRecurring();
  }

  Future<void> _perform(Future<String?> Function() action) async {
    if (_busy) return;
    final failure = context.strings.backupFailure;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final result = await action();
      if (mounted) setState(() => _message = result);
    } catch (_) {
      if (mounted) setState(() => _message = failure);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }
}

Future<({String? password})?> chooseBackupProtection(
  BuildContext context,
  String title,
) async {
  final strings = context.strings;
  bool encrypted = true;
  String? key;
  var password = '';
  var repeated = '';
  ({String? password})? selected;
  final done = await showManagementForm(
    context,
    title,
    (_, redraw) => [
      LedgerSwitch(
        strings.backupEncrypted,
        value: encrypted,
        onChanged: (value) => redraw(() => encrypted = value),
      ),
      LedgerSection(
        key: const ValueKey('backup-encryption'),
        child: !encrypted
            ? Text(strings.plainWarning)
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: LedgerSpace.sm,
                children: [
                  Text(strings.recoveryPasswordHint),
                  if (key case final value?)
                    Text(value, style: LedgerType.body(context.tones.ink)),
                  if (key == null) ...[
                    LedgerTextField(
                      label: strings.recoveryPassword,
                      initial: password,
                      password: true,
                      onChanged: (value) => password = value,
                    ),
                    LedgerTextField(
                      label: strings.confirmPassword,
                      initial: repeated,
                      password: true,
                      onChanged: (value) => repeated = value,
                    ),
                    LedgerButton(
                      label: strings.generateRecoveryKey,
                      onPressed: () => redraw(() => key = recoveryKey()),
                    ),
                  ] else
                    LedgerButton(
                      label: strings.copyRecoveryKey,
                      onPressed: () => securityChannel.invokeMethod<void>(
                        'copyRecovery',
                        {'secret': key!},
                      ),
                    ),
                ],
              ),
      ),
    ],
    () async {
      if (encrypted && key == null && password != repeated) {
        throw PrivacyInput(strings.passwordMismatch);
      }
      if (encrypted &&
          key == null &&
          (password.length < 12 || password.length > 512)) {
        throw PrivacyInput(strings.recoveryPasswordHint);
      }
      selected = (password: encrypted ? key ?? password : null);
    },
  );
  return done ? selected : null;
}

Future<String?> backupRecoveryInput(BuildContext context) async {
  final strings = context.strings;
  var password = '';
  final done = await showManagementForm(
    context,
    strings.recoveryPassword,
    (_, _) => [
      LedgerTextField(
        label: strings.recoveryPassword,
        initial: '',
        password: true,
        onChanged: (value) => password = value,
      ),
    ],
    () async {
      if (password.isEmpty || password.length > 512) {
        throw PrivacyInput(strings.recoveryPasswordHint);
      }
    },
  );
  return done ? password : null;
}
