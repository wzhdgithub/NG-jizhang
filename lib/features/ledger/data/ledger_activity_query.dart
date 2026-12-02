part of 'drift_ledger_repository.dart';

typedef ActivityCursor = ({String id, DateTime occurredAt, int worth});
typedef ActivityHit = ({
  TransactionSummary entry,
  String bookId,
  String bookName,
  Currency bookCurrency,
  String? categoryName,
  int? categoryContribution,
  int worth,
});

typedef _ActivityScope = ({String? search, String where, List<Object> values});
const _worth = 'ABS(e.book_minor)';
const _activityTables = '''
  FROM transactions t
  JOIN transaction_entries e ON e.transaction_id = t.id AND e.ordinal = 0
  JOIN books b ON b.id = t.book_id
''';
const _activitySplits = '''
  FROM transaction_splits s
  JOIN categories k ON s.category_id = k.id
  LEFT JOIN categories target ON k.merged_id = target.id
''';

String _activityCategoryMatch(ActivityFilter filter) {
  if (filter.rawCategory) return 'k.id = ?';
  const canonical = 'COALESCE(k.merged_id, k.id) = ?';
  return filter.includeCategoryChildren
      ? '($canonical OR (CASE WHEN k.merged_id IS NULL THEN k.parent_id ELSE target.parent_id END) = ?)'
      : canonical;
}

List<String> _activityCategoryArgs(ActivityFilter filter) => [
  filter.categoryId!,
  if (filter.includeCategoryChildren && !filter.rawCategory) filter.categoryId!,
];

String _activityCategoryValue(ActivityFilter filter) =>
    '(SELECT SUM(s.book_minor) $_activitySplits '
    'WHERE s.transaction_id = t.id AND ${_activityCategoryMatch(filter)})';

String _activityFlowValue(ActivityFilter filter, CategoryKind kind) {
  final value = filter.categoryId == null ? _worth : 's.book_minor';
  return kind == CategoryKind.income
      ? "CASE WHEN t.kind = 'income' THEN $value ELSE 0 END"
      : "CASE t.kind WHEN 'expense' THEN $value WHEN 'refund' THEN -$value ELSE 0 END";
}

const _activityFlowCategoryJoin = """
  JOIN transaction_splits s ON s.transaction_id = t.id
  JOIN categories k ON s.category_id = k.id
  LEFT JOIN categories target ON k.merged_id = target.id
""";

extension LedgerActivitySearch on DriftLedgerRepository {
  Future<List<ActivityHit>> searchActivity(
    ActivityFilter filter, {
    ActivityCursor? after,
    int limit = 31,
    bool deleted = false,
  }) async {
    RangeError.checkValueInInterval(limit, 1, 200, 'limit');
    final newest = filter.order == EntryOrder.newest;
    final byDate = newest || filter.order == EntryOrder.oldest;
    final descending = newest || filter.order == EntryOrder.highest;
    final direction = descending ? 'DESC' : 'ASC';
    final cursorOperator = descending ? '<' : '>';
    final scope = await _activityScope(filter, deleted: deleted);
    final cursor = after == null
        ? ''
        : byDate
        ? 'AND (t.occurred_at, t.id) $cursorOperator (?, ?)'
        : 'AND ($_worth, t.occurred_at, t.id) $cursorOperator (?, ?, ?)';
    final rows = await _db.rows(
      '''
      ${scope.search == null ? '' : _searchNames}
      SELECT t.*, e.account_id, e.minor, e.currency_code, c.scale,
        b.name AS book_name, b.currency_code AS valuation_currency, bc.scale AS valuation_scale,
        $_worth AS worth, category.id AS category_id, category.name AS category_name,
        parent.name AS parent_name,
        ${filter.categoryId == null ? 'NULL' : _activityCategoryValue(filter)} AS category_contribution
      $_activityTables
      JOIN currencies c ON c.code = e.currency_code
      JOIN currencies bc ON bc.code = b.currency_code
      LEFT JOIN categories category ON category.id = (
        SELECT COALESCE(k.merged_id, s.category_id)
        FROM transaction_splits s JOIN categories k ON k.id = s.category_id
        WHERE s.transaction_id = t.id ORDER BY s.category_id LIMIT 1
      )
      LEFT JOIN categories parent ON parent.id = category.parent_id
      WHERE ${scope.where} $cursor
      ORDER BY ${byDate ? '' : '$_worth $direction, '}t.occurred_at $direction, t.id $direction
      LIMIT ?
      ''',
      [
        ?scope.search,
        if (filter.categoryId != null) ..._activityCategoryArgs(filter),
        ...scope.values,
        if (after != null) ...[
          if (!byDate) after.worth,
          after.occurredAt.millisecondsSinceEpoch,
          after.id,
        ],
        limit,
      ],
    );
    return rows.map((row) {
      final entry = _summaryRow(row);
      final category = row.readNullable<String>('category_name');
      final parent = row.readNullable<String>('parent_name');
      final contribution = row.readNullable<int>('category_contribution');
      return (
        entry: entry,
        bookId: row.read<String>('book_id'),
        bookName: row.read<String>('book_name'),
        bookCurrency: Currency(
          row.read<String>('valuation_currency'),
          row.read<int>('valuation_scale'),
        ),
        categoryName: parent == null ? category : '$parent · $category',
        categoryContribution:
            contribution != null && entry.kind == TransactionKind.refund
            ? -contribution
            : contribution,
        worth: row.read<int>('worth'),
      );
    }).toList();
  }

  Future<Map<Currency, BookTotals>> activityTotals(
    ActivityFilter filter,
  ) async {
    final scope = await _activityScope(filter, sumCategory: true);
    final byCategory = filter.categoryId != null;
    final rows = await _db.rows(
      '''
      ${scope.search == null ? '' : _searchNames}
      SELECT b.currency_code, c.scale,
        ${LedgerStore.sumSql(_activityFlowValue(filter, CategoryKind.income), 'income')},
        ${LedgerStore.sumSql(_activityFlowValue(filter, CategoryKind.expense), 'expense')}
      $_activityTables
      JOIN currencies c ON c.code = b.currency_code
      ${byCategory ? _activityFlowCategoryJoin : ''}
      WHERE ${scope.where}
      GROUP BY b.currency_code, c.scale
      ''',
      [?scope.search, ...scope.values],
    );
    return {
      for (final row in rows)
        Currency(row.read<String>('currency_code'), row.read<int>('scale')): (
          income: LedgerStore.sumValue(row, 'income'),
          expense: LedgerStore.sumValue(row, 'expense'),
        ),
    };
  }

  Future<Map<int, BookTotals>> activityTotalsByDay(
    ActivityFilter filter,
    DateTime month,
  ) async {
    final days = DateTime(month.year, month.month + 1, 0).day;
    final scope = await _activityScope(
      filter.change(text: filter.text, range: calendarMonth(month)),
      sumCategory: true,
    );
    final windows = List.filled(days, '(?, ?, ?)').join(', ');
    final byCategory = filter.categoryId != null;
    final rows = await _db.rows(
      '''
      ${scope.search == null ? 'WITH' : '$_searchNames,'} days(day, start, end) AS (VALUES $windows)
      SELECT d.day,
        ${LedgerStore.sumSql(_activityFlowValue(filter, CategoryKind.income), 'income')},
        ${LedgerStore.sumSql(_activityFlowValue(filter, CategoryKind.expense), 'expense')}
      $_activityTables
      JOIN days d ON t.occurred_at >= d.start AND t.occurred_at < d.end
      ${byCategory ? _activityFlowCategoryJoin : ''}
      WHERE ${scope.where} AND t.kind IN ('income', 'expense', 'refund')
      GROUP BY d.day
      ''',
      [
        ?scope.search,
        for (var day = 1; day <= days; day++) ...[
          day,
          DateTime(month.year, month.month, day).millisecondsSinceEpoch,
          DateTime(month.year, month.month, day + 1).millisecondsSinceEpoch,
        ],
        ...scope.values,
      ],
    );
    return {
      for (final row in rows)
        row.read<int>('day'): (
          income: LedgerStore.sumValue(row, 'income'),
          expense: LedgerStore.sumValue(row, 'expense'),
        ),
    };
  }

  Future<_ActivityScope> _activityScope(
    ActivityFilter filter, {
    bool deleted = false,
    bool sumCategory = false,
  }) async {
    final ranged = filter.range;
    final byDate =
        filter.order == EntryOrder.newest || filter.order == EntryOrder.oldest;
    final text = filter.text.trim();
    final searching = text.isNotEmpty;
    final book = filter.bookId == null ? null : await _book(filter.bookId!);
    final currency = filter.valuationCurrency ?? book?.currency.code;
    if (ranged != null && !ranged.start.isBefore(ranged.end) ||
        (filter.minimum != null && filter.minimum! < 0) ||
        (filter.maximum != null && filter.maximum! < (filter.minimum ?? 0)) ||
        (currency == null &&
            (!byDate || filter.minimum != null || filter.maximum != null))) {
      throw const LedgerException(LedgerError.invalidManagement);
    }
    final clauses = [
      't.deleted_at IS ${deleted ? 'NOT ' : ''}NULL',
      if (book != null) 't.book_id = ?',
      if (filter.valuationCurrency != null) 'b.currency_code = ?',
      if (ranged != null) 't.occurred_at >= ? AND t.occurred_at < ?',
      if (filter.kind != null) 't.kind = ?',
      if (filter.flow == CategoryKind.expense) "t.kind IN ('expense','refund')",
      if (filter.flow == CategoryKind.income) "t.kind = 'income'",
      if (filter.accountId != null)
        '''
        EXISTS (SELECT 1 FROM transaction_entries a
          WHERE a.transaction_id = t.id AND a.account_id = ?)
      ''',
      if (filter.categoryId != null)
        sumCategory
            ? _activityCategoryMatch(filter)
            : '''
        EXISTS (
          SELECT 1 $_activitySplits
          WHERE s.transaction_id = t.id AND ${_activityCategoryMatch(filter)}
        )
      ''',
      if (filter.tagId != null)
        '''
        EXISTS (SELECT 1 FROM transaction_tags x WHERE x.transaction_id = t.id AND x.tag_id = ?)
      ''',
      if (searching)
        '''
        (instr(lower(COALESCE(t.memo, '')), (SELECT value FROM needle)) > 0 OR
         CASE WHEN EXISTS (SELECT 1 FROM named_accounts) THEN EXISTS (
           SELECT 1 FROM transaction_entries a
           WHERE a.transaction_id = t.id AND a.account_id IN (SELECT id FROM named_accounts)
         ) END OR
         CASE WHEN EXISTS (SELECT 1 FROM named_categories) THEN EXISTS (
           SELECT 1 FROM transaction_splits s
           WHERE s.transaction_id = t.id AND s.category_id IN (SELECT id FROM named_categories)
         ) END OR
         CASE WHEN EXISTS (SELECT 1 FROM named_tags) THEN EXISTS (
           SELECT 1 FROM transaction_tags x
           WHERE x.transaction_id = t.id AND x.tag_id IN (SELECT id FROM named_tags)
         ) END)
      ''',
      if (filter.minimum != null) '$_worth >= ?',
      if (filter.maximum != null) '$_worth <= ?',
    ];
    return (
      search: searching ? text : null,
      where: clauses.join(' AND '),
      values: [
        if (book != null) book.id,
        if (filter.valuationCurrency != null) filter.valuationCurrency!,
        if (ranged != null) ...[
          ranged.start.millisecondsSinceEpoch,
          ranged.end.millisecondsSinceEpoch,
        ],
        if (filter.kind != null) filter.kind!.name,
        if (filter.accountId != null) filter.accountId!,
        if (filter.categoryId != null) ..._activityCategoryArgs(filter),
        if (filter.tagId != null) filter.tagId!,
        if (filter.minimum != null) filter.minimum!,
        if (filter.maximum != null) filter.maximum!,
      ],
    );
  }

  Future<Map<int, BookTotals>> totalsByDay(
    String bookId,
    DateTime month,
  ) async {
    await _book(bookId);
    return _store.totalsByDay(bookId, month);
  }

  Future<Portfolio> portfolio(String bookId) => _db.transaction(() async {
    final book = await _book(bookId);
    final positions = <Currency, AssetPosition>{};
    final balances = <WalletBalance>[];
    var assets = BigInt.zero;
    var liabilities = BigInt.zero;
    var complete = true;
    for (final profile in await wallets(book.id)) {
      final balance = await _store.balance(profile.account);
      final position = (wallet: profile, minor: balance.minor);
      balances.add(position);
      final currency = balance.account.currency;
      var economic = position.economicMinor;
      final previous = positions[currency];
      positions[currency] = (
        currency: currency,
        assets:
            (previous?.assets ?? BigInt.zero) +
            (economic.isNegative ? BigInt.zero : economic),
        liabilities:
            (previous?.liabilities ?? BigInt.zero) +
            (economic.isNegative ? -economic : BigInt.zero),
      );
      if (currency != book.currency && economic != BigInt.zero) {
        final rate = profile.valuationRate;
        if (rate == null) {
          complete = false;
          continue;
        }
        economic = roundRatio(
          economic * rate.numerator * book.currency.factor,
          rate.denominator * currency.factor,
        );
      }
      if (economic.isNegative) {
        liabilities -= economic;
      } else {
        assets += economic;
      }
    }
    return (
      balances: balances,
      native: positions.values.toList(),
      valued: complete
          ? (currency: book.currency, assets: assets, liabilities: liabilities)
          : null,
    );
  });

  Future<Map<Currency, BookTotals>> totalsAcrossBooks(
    DateRange range,
  ) => _db.transaction(() async {
    final result = <Currency, BookTotals>{};
    for (final profile in await bookProfiles()) {
      final book = profile.book;
      final current = await totals(book.id, start: range.start, end: range.end);
      final previous =
          result[book.currency] ?? (income: BigInt.zero, expense: BigInt.zero);
      result[book.currency] = (
        income: previous.income + current.income,
        expense: previous.expense + current.expense,
      );
    }
    return result;
  });
}

// Resolve names once. A name with no matches skips the correlated
// transaction lookup even when the memo search scans the full ledger.
const _searchNames = '''
  WITH needle(value) AS (VALUES (lower(?))),
    named_accounts(id) AS MATERIALIZED (
      SELECT id FROM accounts, needle WHERE instr(lower(name), needle.value) > 0
    ),
    named_categories(id) AS MATERIALIZED (
      SELECT k.id FROM categories k
      LEFT JOIN categories target ON k.merged_id = target.id
      CROSS JOIN needle
      WHERE instr(lower(k.name), needle.value) > 0
        OR instr(lower(COALESCE(target.name, '')), needle.value) > 0
    ),
    named_tags(id) AS MATERIALIZED (
      SELECT id FROM tags, needle WHERE instr(lower(name), needle.value) > 0
    )
''';

TransactionSummary _summaryRow(QueryRow row) => (
  cursor: (
    id: row.read<String>('id'),
    occurredAt: DateTime.fromMillisecondsSinceEpoch(
      row.read<int>('occurred_at'),
      isUtc: true,
    ),
  ),
  version: row.read<String>('version_id'),
  kind: TransactionKind.values.byName(row.read<String>('kind')),
  memo: row.readNullable<String>('memo'),
  accountId: row.readNullable<String>('account_id'),
  categoryId: row.readNullable<String>('category_id'),
  amount: row.readNullable<int>('minor') == null
      ? null
      : Money(
          Currency(row.read<String>('currency_code'), row.read<int>('scale')),
          row.read<int>('minor'),
        ),
);
