part of 'drift_ledger_repository.dart';

extension LedgerWidgetStats on DriftLedgerRepository {
  Future<({BookTotals flow, int count})> widgetDaily(
    ReportScope scope,
    DateRange day,
  ) async {
    final rows = await _db.one(
      '''
      SELECT COUNT(*) AS count FROM transactions t
      WHERE t.deleted_at IS NULL AND t.kind IN ('income', 'expense', 'refund', 'transfer')
        AND t.occurred_at >= ? AND t.occurred_at < ? AND ${_reportBookClause(scope)}
      ''',
      [
        day.start.millisecondsSinceEpoch,
        day.end.millisecondsSinceEpoch,
        scope.bookId ?? scope.currency.code,
      ],
    );
    return (
      flow: (await _reportWindows(scope, [day])).single.flow,
      count: rows!.read<int>('count'),
    );
  }

  Future<List<String>> widgetDiary(String? bookId, DateTime now) async {
    final rows = await _db.rows(
      '''
      SELECT DISTINCT strftime('%Y-%m-%d', t.occurred_at / 1000.0, 'unixepoch', 'localtime') AS day
      FROM transactions t WHERE t.deleted_at IS NULL AND t.occurred_at < ?
        AND t.kind IN ('income', 'expense', 'transfer', 'refund')
        ${bookId == null ? '' : 'AND t.book_id = ?'}
      ''',
      [calendarDay(now).end.millisecondsSinceEpoch, ?bookId],
    );
    return rows.map((row) => row.readNullable<String>('day')).nonNulls.toList();
  }

  Future<BookTotals> widgetFlow(ReportScope scope, DateRange range) async =>
      (await _reportWindows(scope, [range])).single.flow;

  Future<List<ExpenseSlice>> widgetCategories(
    ReportScope scope,
    DateRange range,
  ) => _expenseDistribution(scope, range);

  Future<({List<TrendPoint> points, BookTotals previous, BigInt opening})>
  widgetTrend(
    ReportScope scope,
    DateRange range,
    ReportGrain grain,
    DateTime now, {
    required bool assets,
  }) async {
    final periods = reportPeriods(range, asOf: now);
    final windows = reportWindows(periods.current, grain);
    final flows = await _reportWindows(scope, [...windows, periods.previous]);
    final closing = assets
        ? (await _reportAssets(
            scope,
            periods.current.end,
          )).fold(BigInt.zero, (sum, row) => sum + row.minor)
        : BigInt.zero;
    final opening =
        closing -
        flows
            .take(windows.length)
            .fold(BigInt.zero, (sum, row) => sum + row.delta);
    var net = opening;
    return (
      points: [
        for (final (index, window) in windows.indexed)
          (
            range: window,
            flow: flows[index].flow,
            netAssets: net += flows[index].delta,
          ),
      ],
      previous: flows.last.flow,
      opening: opening,
    );
  }
}
