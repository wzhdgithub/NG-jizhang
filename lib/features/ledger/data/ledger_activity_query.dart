part of 'drift_ledger_repository.dart';

typedef ActivityCursor = ({String id, DateTime occurredAt, int worth});
typedef ActivityHit = ({
  TransactionSummary entry,
  String bookId,
  String bookName,
  Currency bookCurrency,
  int worth,
});

extension LedgerActivitySearch on DriftLedgerRepository {
  Future<List<ActivityHit>> searchActivity(
    ActivityFilter filter, {
    ActivityCursor? after,
    int limit = 31,
    bool deleted = false,
  }) async {
    RangeError.checkValueInInterval(limit, 1, 200, 'limit');
    final primary = 'ABS(e.book_minor)';
    final ranged = filter.range;
    final newest = filter.order == EntryOrder.newest;
    final byDate = newest || filter.order == EntryOrder.oldest;
    final descending = newest || filter.order == EntryOrder.highest;
    final direction = descending ? 'DESC' : 'ASC';
    final cursorOperator = descending ? '<' : '>';
    final text = filter.text.trim();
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
        '''
        EXISTS (
          SELECT 1 FROM transaction_splits s
          JOIN categories k ON s.category_id = k.id
          LEFT JOIN categories target ON k.merged_id = target.id
          WHERE s.transaction_id = t.id AND (
            ${filter.rawCategory ? 'k.id' : 'COALESCE(k.merged_id, k.id)'} = ? OR ${filter.includeCategoryChildren && !filter.rawCategory ? '(CASE WHEN k.merged_id IS NULL THEN k.parent_id ELSE target.parent_id END) = ?' : '0'}
          )
        )
      ''',
      if (filter.tagId != null)
        '''
        EXISTS (SELECT 1 FROM transaction_tags x WHERE x.transaction_id = t.id AND x.tag_id = ?)
      ''',
      if (text.isNotEmpty)
        '''
        (instr(lower(COALESCE(t.memo, '')), lower(?)) > 0 OR
         EXISTS (SELECT 1 FROM transaction_entries a JOIN accounts w ON a.account_id = w.id
           WHERE a.transaction_id = t.id AND instr(lower(w.name), lower(?)) > 0) OR
         EXISTS (SELECT 1 FROM transaction_splits s JOIN categories k ON s.category_id = k.id
           LEFT JOIN categories target ON k.merged_id = target.id
           WHERE s.transaction_id = t.id AND (instr(lower(k.name), lower(?)) > 0
             OR instr(lower(COALESCE(target.name, '')), lower(?)) > 0)) OR
         EXISTS (SELECT 1 FROM transaction_tags x JOIN tags g ON x.tag_id = g.id
           WHERE x.transaction_id = t.id AND instr(lower(g.name), lower(?)) > 0))
      ''',
      if (filter.minimum != null) '$primary >= ?',
      if (filter.maximum != null) '$primary <= ?',
      if (after != null)
        byDate
            ? '(t.occurred_at, t.id) $cursorOperator (?, ?)'
            : '($primary, t.occurred_at, t.id) $cursorOperator (?, ?, ?)',
    ];
    final rows = await _db.rows(
      '''
      SELECT t.*, e.account_id, e.minor, e.currency_code, c.scale,
        b.name AS book_name, b.currency_code AS valuation_currency, bc.scale AS valuation_scale,
        $primary AS worth,
        (SELECT COALESCE(k.merged_id, s.category_id)
          FROM transaction_splits s JOIN categories k ON s.category_id = k.id
          WHERE s.transaction_id = t.id ORDER BY s.category_id LIMIT 1) AS category_id
      FROM transactions t
      JOIN transaction_entries e ON e.transaction_id = t.id AND e.ordinal = 0
      JOIN currencies c ON c.code = e.currency_code
      JOIN books b ON b.id = t.book_id
      JOIN currencies bc ON bc.code = b.currency_code
      WHERE ${clauses.join(' AND ')}
      ORDER BY ${byDate ? '' : '$primary $direction, '}t.occurred_at $direction, t.id $direction
      LIMIT ?
    ''',
      [
        if (book != null) book.id,
        if (filter.valuationCurrency != null) filter.valuationCurrency!,
        if (ranged != null) ...[
          ranged.start.millisecondsSinceEpoch,
          ranged.end.millisecondsSinceEpoch,
        ],
        if (filter.kind != null) filter.kind!.name,
        if (filter.accountId != null) filter.accountId!,
        if (filter.categoryId != null) ...[
          filter.categoryId!,
          if (filter.includeCategoryChildren && !filter.rawCategory)
            filter.categoryId!,
        ],
        if (filter.tagId != null) filter.tagId!,
        if (text.isNotEmpty)
          for (var index = 0; index < 5; index++) text,
        if (filter.minimum != null) filter.minimum!,
        if (filter.maximum != null) filter.maximum!,
        if (after != null) ...[
          if (!byDate) after.worth,
          after.occurredAt.millisecondsSinceEpoch,
          after.id,
        ],
        limit,
      ],
    );
    return [
      for (final row in rows)
        (
          entry: _summaryRow(row),
          bookId: row.read<String>('book_id'),
          bookName: row.read<String>('book_name'),
          bookCurrency: Currency(
            row.read<String>('valuation_currency'),
            row.read<int>('valuation_scale'),
          ),
          worth: row.read<int>('worth'),
        ),
    ];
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
      balances.add((wallet: profile, minor: balance.minor));
      final currency = balance.account.currency;
      var economic = balance.account.kind == AccountKind.asset
          ? balance.minor
          : -balance.minor;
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
