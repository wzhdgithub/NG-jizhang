import 'dart:io';
import 'dart:math';

import 'package:accounting/app/bootstrap/ledger_storage.dart';
import 'package:accounting/core/security/backup_envelope.dart';
import 'package:accounting/features/backup/data/ledger_backups.dart';
import 'package:accounting/features/ledger/application/ledger_view_models.dart';
import 'package:accounting/features/ledger/application/management_view_models.dart';
import 'package:accounting/features/security/application/privacy_controller.dart';
import 'package:accounting/features/sync/application/cloud_tasks.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

const documentsChannel = MethodChannel('dev.localfinance.accounting/documents');
final privateDataDirectoryProvider = FutureProvider<Directory>(
  (ref) => androidLedgerDirectory(),
);

final ledgerBackupsProvider = FutureProvider<LedgerBackups>((ref) async {
  final db = ref.watch(ledgerDatabaseProvider);
  final directory = await ref.watch(privateDataDirectoryProvider.future);
  return LedgerBackups(directory, db);
});
final backupHistoryProvider = FutureProvider.autoDispose<List<LocalBackup>>((
  ref,
) async {
  final backups = await ref.watch(ledgerBackupsProvider.future);
  return backups.history();
});

Future<File?> openLedgerDocument(int maxBytes) async {
  final path = await documentsChannel.invokeMethod<String>('open', {
    'max': maxBytes,
  });
  return path == null ? null : File(path);
}

Future<bool> saveLedgerDocument(File file, String name, String mime) async =>
    await documentsChannel.invokeMethod<bool>('save', {
      'path': file.path,
      'name': name,
      'mime': mime,
    }) ??
    false;

Future<File?> openBackupDocument() =>
    openLedgerDocument(maxBackupSize + 1048576);

Future<int?> nextMaintenance(
  DateTime? recurring,
  LedgerBackups backups,
  bool automatic,
) async {
  final bill = recurring?.millisecondsSinceEpoch;
  if (!automatic) return bill;
  final backup = await backups.nextAutomatic() ?? 0;
  return bill == null ? backup : min(bill, backup);
}

Future<int?> nextForegroundMaintenance(
  DateTime? recurring,
  LedgerBackups backups,
) async {
  final state = await securityChannel.invokeMapMethod<String, bool>('state');
  final local = await nextMaintenance(
    recurring,
    backups,
    state?['automatic'] == true,
  );
  try {
    final profile = await loadCloudProfile(securityChannel);
    return earliestMaintenance(
      local,
      profile == null
          ? null
          : await CloudTasks(
              profile,
              backups.database,
              backups.directory,
              securityChannel,
            ).next(),
    );
  } catch (_) {
    return local;
  }
}

void refreshReplacedLedger(WidgetRef ref) {
  ref.read(ledgerRevisionProvider.notifier).changed();
  ref.read(catalogRevisionProvider.notifier).changed();
  ref.read(extensionRevisionProvider.notifier).changed();
}
