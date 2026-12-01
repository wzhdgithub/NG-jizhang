import 'dart:io';
import 'dart:math';

import 'package:accounting/core/database/ledger_database.dart';
import 'package:accounting/features/backup/application/backup_actions.dart';
import 'package:accounting/features/backup/data/ledger_backups.dart';
import 'package:accounting/features/ledger/application/extension_actions.dart';
import 'package:accounting/features/ledger/data/drift_ledger_repository.dart';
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
      final password = await recurringChannel.invokeMethod<String>(
        'automaticPassword',
      );
      if (password != null) {
        backedUp = await backups.runAutomatic(password);
        scheduled = await nextMaintenance(result.next, backups, true);
      }
    } catch (_) {
      final retryAt = DateTime.now()
          .add(const Duration(hours: 1))
          .millisecondsSinceEpoch;
      scheduled = scheduled == null ? retryAt : min(scheduled, retryAt);
    }
    outcome = {
      'next': scheduled,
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
