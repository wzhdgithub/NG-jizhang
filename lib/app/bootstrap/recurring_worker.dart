import 'dart:io';

import 'package:accounting/core/database/ledger_database.dart';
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
    outcome = {
      'next': result.next?.millisecondsSinceEpoch,
      'notices': result.reminders,
      'entered': result.entered,
    };
  } catch (_) {
    outcome = {'retry': true};
  } finally {
    await db.close();
  }
  await recurringChannel.invokeMethod<void>('complete', outcome);
}
