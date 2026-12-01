import 'dart:io';
import 'dart:math';

import 'package:accounting/core/database/ledger_database.dart';
import 'package:accounting/features/backup/application/backup_actions.dart';
import 'package:accounting/features/backup/data/ledger_backups.dart';
import 'package:accounting/features/ledger/application/extension_actions.dart';
import 'package:accounting/features/ledger/data/drift_ledger_repository.dart';
import 'package:accounting/features/sync/application/cloud_tasks.dart';
import 'package:flutter/widgets.dart';

Future<void> runRecurringWorker(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  final db = LedgerDatabase.open(
    File.fromUri(Directory(args.single).uri.resolve('ledger.sqlite')),
  );
  Map<String, Object?> outcome;
  try {
    final result = await DriftLedgerRepository(db).generateDue(DateTime.now());
    final backups = LedgerBackups(Directory(args.single), db);
    var scheduled = result.next?.millisecondsSinceEpoch;
    var backedUp = false;
    try {
      final automatic = await recurringChannel.invokeMapMethod<String, Object?>(
        'automaticBackup',
      );
      if (automatic?['enabled'] == true) {
        backedUp = await backups.runAutomatic(
          automatic?['password'] as String?,
        );
        scheduled = await nextMaintenance(result.next, backups, true);
      }
    } catch (_) {
      final retryAt = DateTime.now()
          .add(const Duration(hours: 1))
          .millisecondsSinceEpoch;
      scheduled = scheduled == null ? retryAt : min(scheduled, retryAt);
    }
    var synced = false;
    try {
      final profile = await loadCloudProfile(recurringChannel);
      if (profile != null) {
        final tasks = CloudTasks(
          profile,
          db,
          Directory(args.single),
          recurringChannel,
        );
        synced = await tasks.runDue();
        scheduled = earliestMaintenance(scheduled, await tasks.next());
      }
    } catch (_) {
      final retry = DateTime.now()
          .add(const Duration(hours: 1))
          .millisecondsSinceEpoch;
      scheduled = earliestMaintenance(scheduled, retry);
    }
    outcome = {
      'next': scheduled,
      'synced': synced,
      'notices': result.reminders,
      'entered': result.entered,
      'backedUp': backedUp,
    };
  } catch (_) {
    outcome = {'retry': true};
  } finally {
    await db.close();
  }
  await recurringChannel.invokeMethod<void>('complete', outcome);
}
