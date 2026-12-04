import 'dart:async';
import 'dart:io';

import 'package:accounting/core/database/ledger_database.dart';
import 'package:accounting/features/ledger/data/drift_ledger_repository.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

const _storageChannel = MethodChannel(
  'dev.localfinance.accounting/ledger-storage',
);

Future<Directory> androidLedgerDirectory() async {
  final path = await _storageChannel.invokeMethod<String>('privateDirectory');
  if (path == null || path.isEmpty) {
    throw StateError('Missing private ledger directory');
  }
  return Directory(path);
}

final appStorageStatsProvider = FutureProvider.autoDispose((ref) async {
  return (await _storageChannel.invokeMapMethod<String, int>('stats'))!;
});

final ledgerDatabaseProvider = Provider<LedgerDatabase>((ref) {
  final database = LedgerDatabase.lazyFile(() async {
    final directory = await androidLedgerDirectory();
    return File.fromUri(directory.uri.resolve('ledger.sqlite'));
  });
  ref.onDispose(() => unawaited(database.close()));
  return database;
});

final ledgerRepositoryProvider = Provider<DriftLedgerRepository>(
  (ref) => DriftLedgerRepository(ref.watch(ledgerDatabaseProvider)),
);

final ledgerStorageReadyProvider = FutureProvider<void>((ref) async {
  await ref.watch(ledgerRepositoryProvider).outbox.localDeviceId();
});
