part of 'drift_ledger_repository.dart';

typedef AssetSlice = ({
  String id,
  String bookId,
  String name,
  BigInt minor,
  DateTime firstDay,
});
typedef LedgerReport = ({
  ReportPeriods periods,
  BigInt dailyExpense,
  BookTotals total,
  BookTotals previous,
  BookTotals annual,
  List<TrendPoint> points,
  List<ExpenseSlice> expenses,
  List<AssetSlice> assets,
  List<ActivityHit> largest,
});

const _income = "CASE WHEN e.bucket = 'income' THEN -e.book_minor ELSE 0 END";
const _expense = "CASE WHEN e.bucket = 'expense' THEN e.book_minor ELSE 0 END";
const _accountValue =
    "CASE WHEN e.bucket = 'account' THEN e.book_minor ELSE 0 END";
const _expenseSplit =
    "CASE WHEN t.kind = 'refund' THEN -s.book_minor ELSE s.book_minor END";

typedef LedgerActivityPage = ({
  List<TransactionSummary> entries,
  Map<DateTime, BookTotals> totals,
});

extension LedgerReports on DriftLedgerRepository {
  Future<LedgerActivityPage> activityPage(
    String bookId, {
    TransactionCursor? before,
    required int pageSize,
    bool deleted = false,
  }) => _db.transaction(() async {
    final entries = await list(
      bookId,
      before: before,
      limit: pageSize + 1,
      deleted: deleted,
    );
    if (entries.isEmpty || deleted) {
      return (entries: entries, totals: const <DateTime, BookTotals>{});
    }
    final days = entries
        .take(pageSize)
        .map((entry) => calendarDay(entry.cursor.occurredAt.toLocal()))
        .toSet()
        .toList();
    final values = await _store.flowWindows(bookId, days);
    return (
      entries: entries,
      totals: {
        for (final day in days)
          day.start:
              values[day.start] ?? (income: BigInt.zero, expense: BigInt.zero),
      },
    );
  });

  Future<LedgerReport> report(
    ReportScope scope,
    DateRange range,
    ReportGrain grain, {
    DateTime? asOf,
  }) => _db.transaction(() async {
    if (scope.bookId != null &&
        (await _book(scope.bookId!)).currency != scope.currency) {
      throw const LedgerException(LedgerError.wrongCurrency);
    }
    final periods = reportPeriods(range, asOf: asOf);
    final current = periods.current;
    final windows = reportWindows(current, reportGrainFor(range, grain));
    final rows = await _reportWindows(scope, [
      ...windows,
      periods.previous,
      periods.annual,
    ]);
    final assets = await _reportAssets(scope, current.end);
    // Recover opening value from the closing snapshot and movements in the interval.
    var net =
        assets.fold(BigInt.zero, (total, item) => total + item.minor) -
        rows
            .take(windows.length)
            .fold(BigInt.zero, (sum, row) => sum + row.delta);
    var income = BigInt.zero;
    var expense = BigInt.zero;
    final points = <TrendPoint>[];
    for (final (index, window) in windows.indexed) {
      final bucket = rows[index];
      income += bucket.flow.income;
      expense += bucket.flow.expense;
      net += bucket.delta;
      points.add((range: window, flow: bucket.flow, netAssets: net));
    }
    return (
      periods: periods,
      dailyExpense: roundRatio(
        expense,
        BigInt.from(civilDays(current.start, current.end).clamp(1, 999999999)),
      ),
      total: (income: income, expense: expense),
      previous: rows[windows.length].flow,
      annual: rows.last.flow,
      points: points,
      expenses: await _expenseDistribution(scope, current),
      assets: assets,
      largest: await searchActivity(
        ActivityFilter(
          bookId: scope.bookId,
          valuationCurrency: scope.currency.code,
          range: current,
          kind: TransactionKind.expense,
          order: EntryOrder.highest,
        ),
        limit: 8,
      ),
    );
  });

  Future<List<({BookTotals flow, BigInt delta})>> _reportWindows(
    ReportScope scope,
    List<DateRange> windows,
  ) async {
    final result = <({BookTotals flow, BigInt delta})>[];
    for (var offset = 0; offset < windows.length; offset += 100) {
      final batch = windows.skip(offset).take(100).toList();
      final rows = await _db.rows(
        '''
        WITH windows(position, start_date, end_date) AS
          (VALUES ${List.filled(batch.length, '(?, ?, ?)').join(', ')})
        SELECT w.position, ${LedgerStore.sumSql(_income, 'income')},
          ${LedgerStore.sumSql(_expense, 'expense')}, ${LedgerStore.sumSql(_accountValue, 'delta')}
        FROM windows w
        LEFT JOIN transactions t ON t.deleted_at IS NULL
          AND t.occurred_at >= w.start_date AND t.occurred_at < w.end_date
          AND ${_reportBookClause(scope)}
        LEFT JOIN transaction_entries e ON e.transaction_id = t.id
        GROUP BY w.position ORDER BY w.position
      ''',
        [
          for (final (index, dates) in batch.indexed) ...[
            index,
            dates.start.millisecondsSinceEpoch,
            dates.end.millisecondsSinceEpoch,
          ],
          scope.bookId ?? scope.currency.code,
        ],
      );
      result.addAll(
        rows.map(
          (row) => (
            flow: (
              income: LedgerStore.sumValue(row, 'income'),
              expense: LedgerStore.sumValue(row, 'expense'),
            ),
            delta: LedgerStore.sumValue(row, 'delta'),
          ),
        ),
      );
    }
    return result;
  }

  Future<List<AssetSlice>> _reportAssets(
    ReportScope scope,
    DateTime end,
  ) async {
    final rows = await _db.rows(
      '''
      SELECT a.id, a.book_id, a.name, b.name AS book_name,
        MIN(t.occurred_at) AS first_posting, ${LedgerStore.sumSql('e.book_minor', 'asset')}
      FROM transactions t JOIN transaction_entries e ON t.id = e.transaction_id
      JOIN accounts a ON e.account_id = a.id JOIN books b ON a.book_id = b.id
      WHERE t.deleted_at IS NULL AND t.occurred_at < ? AND ${_reportBookClause(scope)}
      GROUP BY a.id ORDER BY a.rowid
    ''',
      [end.millisecondsSinceEpoch, scope.bookId ?? scope.currency.code],
    );
    final result =
        [
            for (final row in rows)
              (
                id: row.read<String>('id'),
                bookId: row.read<String>('book_id'),
                name: scope.bookId != null
                    ? row.read<String>('name')
                    : "${row.read<String>('book_name')} · ${row.read<String>('name')}",
                minor: LedgerStore.sumValue(row, 'asset'),
                firstDay: calendarDay(
                  DateTime.fromMillisecondsSinceEpoch(
                    row.read<int>('first_posting'),
                  ),
                ).start,
              ),
          ]
          ..removeWhere((item) => item.minor == BigInt.zero)
          ..sort((a, b) => b.minor.compareTo(a.minor));
    return result;
  }

  Future<List<ExpenseSlice>> _expenseDistribution(
    ReportScope scope,
    DateRange range,
  ) async {
    final rows = await _db.rows(
      '''
      SELECT t.book_id, COALESCE(k.merged_id, k.id) AS category_id,
        COALESCE(m.name, k.name) AS name, b.name AS book_name,
        ${LedgerStore.sumSql(_expenseSplit, 'cost')}
      FROM transactions t JOIN transaction_splits s ON s.transaction_id = t.id
      JOIN categories k ON s.category_id = k.id LEFT JOIN categories m ON m.id = k.merged_id
      JOIN books b ON t.book_id = b.id
      WHERE t.deleted_at IS NULL AND t.kind IN ('expense', 'refund')
        AND t.occurred_at >= ? AND t.occurred_at < ? AND ${_reportBookClause(scope)}
      GROUP BY t.book_id, COALESCE(k.merged_id, k.id)
    ''',
      [
        range.start.millisecondsSinceEpoch,
        range.end.millisecondsSinceEpoch,
        scope.bookId ?? scope.currency.code,
      ],
    );
    final result =
        [
            for (final row in rows)
              (
                bookId: row.read<String>('book_id'),
                id: row.read<String>('category_id'),
                name: scope.bookId != null
                    ? row.read<String>('name')
                    : "${row.read<String>('book_name')} · ${row.read<String>('name')}",
                minor: LedgerStore.sumValue(row, 'cost'),
              ),
          ]
          ..removeWhere((item) => item.minor == BigInt.zero)
          ..sort((left, right) => right.minor.compareTo(left.minor));
    return result;
  }
}

String _reportBookClause(ReportScope scope) => scope.bookId != null
    ? 't.book_id = ?'
    : 't.book_id IN (SELECT id FROM books WHERE currency_code = ?)';
