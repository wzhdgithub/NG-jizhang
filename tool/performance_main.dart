import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:io';
import 'dart:ui';

import 'package:accounting/app/bootstrap/app.dart';
import 'package:accounting/app/bootstrap/ledger_storage.dart';
import 'package:accounting/core/database/ledger_database.dart';
import 'package:accounting/features/ledger/application/ledger_view_models.dart';
import 'package:accounting/features/ledger/data/drift_ledger_repository.dart';
import 'package:accounting/features/ledger/domain/ledger_management.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'synthetic_ledger.dart';

Future<void> main() async {
  if (!kProfileMode) throw StateError('Use the isolated Android Profile build');
  final binding = WidgetsFlutterBinding.ensureInitialized();
  final directory = await androidLedgerDirectory();
  if (!directory.path
      .split(Platform.pathSeparator)
      .contains('dev.localfinance.accounting.benchmark')) {
    throw StateError('Benchmark APK must have an isolated app ID');
  }
  final frames = <FrameTiming>[];
  void collect(List<FrameTiming> batch) => frames.addAll(batch);
  var measuring = false;
  developer.registerExtension('ext.accounting.profile', (_, args) async {
    try {
      final action = args['action'];
      if (action == 'start') {
        if (!measuring) binding.addTimingsCallback(collect);
        measuring = true;
        frames.clear();
        return developer.ServiceExtensionResponse.result('{}');
      }
      if (action == 'stop') {
        await Future<void>.delayed(const Duration(milliseconds: 1200));
        if (measuring) binding.removeTimingsCallback(collect);
        measuring = false;
        final result = jsonEncode({
          'refreshHz':
              binding.platformDispatcher.views.first.display.refreshRate,
          'frames': [
            for (final frame in frames)
              [
                frame.buildDuration.inMicroseconds,
                frame.rasterDuration.inMicroseconds,
              ],
          ],
        });
        frames.clear();
        return developer.ServiceExtensionResponse.result(result);
      }
      final database = LedgerDatabase.open(
        File.fromUri(directory.uri.resolve('ledger.sqlite')),
      );
      try {
        final result = switch (action) {
          'seed' => await seedSyntheticLedger(database),
          'query' => await _queries(database),
          _ => throw ArgumentError('Unknown profile action'),
        };
        return developer.ServiceExtensionResponse.result(jsonEncode(result));
      } finally {
        await database.close();
      }
    } catch (error) {
      return developer.ServiceExtensionResponse.error(
        developer.ServiceExtensionResponse.extensionError,
        error.toString(),
      );
    }
  });
  await runAccountingApp();
}

Future<Map<String, Object>> _queries(LedgerDatabase db) async {
  final repo = DriftLedgerRepository(db);
  final catalog = await repo.openCatalog(defaultCatalog('zh'));
  if (catalog.book.name != syntheticLedgerName) {
    throw StateError('Seed the benchmark ledger first');
  }
  final book = catalog.book;
  final deep = (await db.rows(
    '''
    SELECT id, occurred_at FROM transactions WHERE book_id = ?
    ORDER BY occurred_at DESC, id DESC LIMIT 1 OFFSET 74999
  ''',
    [book.id],
  )).single;
  final date = DateTime.fromMillisecondsSinceEpoch(
    deep.read('occurred_at'),
    isUtc: true,
  );
  final cases = <String, Future<Object> Function()>{
    'dashboardPage': () => repo.activityPage(book.id, pageSize: ledgerPageSize),
    'deepPage': () => repo.activityPage(
      book.id,
      pageSize: ledgerPageSize,
      before: (id: deep.read('id'), occurredAt: date),
    ),
    'searchLatest': () => repo.searchActivity(ActivityFilter(bookId: book.id)),
    'searchAmountOrder': () => repo.searchActivity(
      ActivityFilter(bookId: book.id, order: EntryOrder.highest),
    ),
    'searchNoMatch': () =>
        repo.searchActivity(const ActivityFilter(text: '不存在的合成摘要')),
    'portfolio': () => repo.portfolio(book.id),
  };
  final samples = <String, List<int>>{};
  for (final MapEntry(:key, :value) in cases.entries) {
    final trace = developer.TimelineTask()..start(key);
    try {
      samples[key] = [
        for (var repeat = 0; repeat < 7; repeat++) await _measure(value),
      ];
    } finally {
      trace.finish();
    }
  }
  return {'microseconds': samples};
}

Future<int> _measure(Future<Object> Function() query) async {
  final clock = Stopwatch()..start();
  await query();
  return clock.elapsedMicroseconds;
}
