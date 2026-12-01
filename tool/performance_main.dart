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

const _count = 100000;
const _name = '合成性能账本';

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
          'seed' => await _seed(database),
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
  runAccountingApp();
}

Future<Map<String, Object>> _seed(LedgerDatabase db) async {
  final repo = DriftLedgerRepository(db);
  final seed = defaultCatalog('zh');
  await db.transaction(() async {
    final catalog = await repo.openCatalog(
      seed,
      initialWalletTypes: defaultWalletTypes,
    );
    if (catalog.book.name == _name) return;
    if ((await db.one('SELECT COUNT(*) AS n FROM transactions'))!
            .read<int>('n') !=
        0) {
      throw StateError('Expected an empty benchmark ledger');
    }
    final book = await repo.createBook(_name, seed.currency);
    await repo.seedBook(book, seed, defaultWalletTypes);
    final bench = await repo.catalogForBook(book.id);
    final account = bench.accounts.first;
    final category = bench.categories.values.firstWhere(
      (category) => category.kind.name == 'expense',
    );
    final device = await repo.outbox.localDeviceId();
    final end = DateTime.now().millisecondsSinceEpoch - 60000;
    await db.customStatement(
      '''
      WITH RECURSIVE sample(n) AS (
        VALUES (1) UNION ALL SELECT n + 1 FROM sample WHERE n < ?
      )
      INSERT INTO transactions (id, book_id, version_id, kind, occurred_at, memo)
      SELECT printf('bench-%06d', n), ?, printf('bench-version-%06d', n),
        'expense', ? - n * 900000, printf('合成样本 %06d', n)
      FROM sample
    ''',
      [_count, book.id, end],
    );
    for (final (ordinal, bucket, sign) in [
      (0, 'account', -1),
      (1, 'expense', 1),
    ]) {
      await db.customStatement(
        '''
        INSERT INTO transaction_entries
          (transaction_id, book_id, ordinal, bucket, account_id, currency_code,
            minor, book_minor, rate_numerator, rate_denominator)
        SELECT id, book_id, ?, ?, ?, 'CNY', ?, ?, ?, ?
        FROM transactions WHERE book_id = ?
      ''',
        [
          ordinal,
          bucket,
          ordinal == 0 ? account.id : null,
          sign * 2980,
          sign * 2980,
          ordinal == 0 ? '1' : null,
          ordinal == 0 ? '1' : null,
          book.id,
        ],
      );
    }
    await db.customStatement(
      '''
      INSERT INTO transaction_splits (transaction_id, book_id, category_id, minor, book_minor)
      SELECT id, book_id, ?, 2980, 2980 FROM transactions WHERE book_id = ?
    ''',
      [category.id, book.id],
    );
    // These rows are benchmark fixtures in a package without a WebDAV profile.
    await db.customStatement(
      '''
      INSERT INTO sync_outbox (operation_id, device_id, transaction_id, version_id,
        kind, created_at, payload, sent_at)
      SELECT 'op-' || id, ?, id, version_id, 'upsert', occurred_at, '{}', occurred_at
      FROM transactions WHERE book_id = ?
    ''',
      [device, book.id],
    );
    await repo.activateBook(book.id);
  });
  final count = (await db.one('SELECT COUNT(*) AS n FROM transactions'))!
      .read<int>('n');
  if (count != _count || (await repo.checkIntegrity()).isNotEmpty) {
    throw StateError('Benchmark ledger validation failed');
  }
  return {'count': count, 'ledger': _name};
}

Future<Map<String, Object>> _queries(LedgerDatabase db) async {
  final repo = DriftLedgerRepository(db);
  final catalog = await repo.openCatalog(defaultCatalog('zh'));
  if (catalog.book.name != _name) {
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
