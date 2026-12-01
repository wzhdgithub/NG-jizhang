import 'package:accounting/core/database/ledger_database.dart';
import 'package:accounting/core/money/money.dart';
import 'package:accounting/features/ledger/domain/ledger.dart';
import 'package:accounting/features/ledger/domain/ledger_management.dart';
import 'package:drift/drift.dart';

final class LedgerStore {
  const LedgerStore(this.db);

  final LedgerDatabase db;

  Future<Book?> book(String id) async {
    final row = await db.one(
      '''
      SELECT b.*, c.scale FROM books b JOIN currencies c ON c.code = b.currency_code
      WHERE b.id = ?
      ''',
      [id],
    );
    return row == null
        ? null
        : (id: id, name: row.read<String>('name'), currency: _currency(row));
  }

  Future<Account?> account(String id) async {
    final row = await db.one(
      '''
      SELECT a.*, c.scale FROM accounts a JOIN currencies c ON c.code = a.currency_code
      WHERE a.id = ?
      ''',
      [id],
    );
    return row == null
        ? null
        : (
            id: id,
            bookId: row.read<String>('book_id'),
            name: row.read<String>('name'),
            currency: _currency(row),
            kind: AccountKind.values.byName(row.read<String>('kind')),
          );
  }

  Future<Map<String, Category>> categories(String bookId) async {
    final rows = await db.rows(
      'SELECT * FROM categories WHERE book_id = ? ORDER BY rowid',
      [bookId],
    );
    return {
      for (final row in rows)
        row.read<String>('id'): (
          bookId: bookId,
          id: row.read<String>('id'),
          name: row.read<String>('name'),
          kind: CategoryKind.values.byName(row.read<String>('kind')),
        ),
    };
  }

  Future<LedgerTransaction?> read(String id) async {
    final row = await db.one(
      '''
      SELECT t.*, s.source_type, s.source_key
      FROM transactions t LEFT JOIN transaction_sources s ON s.transaction_id = t.id
      WHERE t.id = ?
      ''',
      [id],
    );
    if (row == null) return null;

    final entries = await db.rows(
      '''
      SELECT e.*, c.scale FROM transaction_entries e
      JOIN currencies c ON c.code = e.currency_code
      WHERE e.transaction_id = ? ORDER BY e.ordinal
      ''',
      [id],
    );
    final allocations = await db.rows(
      '''
      SELECT category_id, minor, book_minor FROM transaction_splits
      WHERE transaction_id = ? ORDER BY category_id
      ''',
      [id],
    );
    final sourceType = row.readNullable<String>('source_type');
    final deletedAt = row.readNullable<int>('deleted_at');
    return (
      id: id,
      bookId: row.read<String>('book_id'),
      version: row.read<String>('version_id'),
      occurredAt: _utc(row.read<int>('occurred_at')),
      memo: row.readNullable<String>('memo'),
      source: sourceType == null
          ? null
          : (type: sourceType, key: row.read<String>('source_key')),
      deletedAt: deletedAt == null ? null : _utc(deletedAt),
      plan: PostingPlan(
        kind: TransactionKind.values.byName(row.read<String>('kind')),
        originalId: row.readNullable<String>('original_id'),
        postings: entries.map(_posting),
        allocations: allocations.map(_allocation),
      ),
    );
  }

  Future<List<ValuedAllocation>> activeRefunds(
    String originalId,
    String excludedId,
  ) async {
    final rows = await db.rows(
      '''
      SELECT s.category_id, s.minor, s.book_minor FROM transactions t
      JOIN transaction_splits s ON s.transaction_id = t.id
      WHERE t.original_id = ? AND t.kind = 'refund' AND t.deleted_at IS NULL AND t.id <> ?
      ''',
      [originalId, excludedId],
    );
    return rows.map(_allocation).toList();
  }

  Future<bool> hasActiveRefund(String id) async =>
      await db.one(
        '''
        SELECT id FROM transactions WHERE original_id = ? AND kind = 'refund'
        AND deleted_at IS NULL LIMIT 1
        ''',
        [id],
      ) !=
      null;

  Future<bool> hasOpening(String accountId, String excludedId) async =>
      await db.one(
        '''
        SELECT t.id FROM transaction_entries e JOIN transactions t ON t.id = e.transaction_id
        WHERE e.account_id = ? AND t.kind = 'opening' AND t.deleted_at IS NULL AND t.id <> ? LIMIT 1
        ''',
        [accountId, excludedId],
      ) !=
      null;

  Future<void> writeEntries(LedgerTransaction entry) async {
    final statements = db.batch((batch) {
      for (final (index, row) in entry.plan.postings.indexed) {
        batch.customStatement(
          '''
          INSERT INTO transaction_entries (
            transaction_id, book_id, ordinal, bucket, account_id, currency_code,
            minor, book_minor, rate_numerator, rate_denominator
          ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
          ''',
          [
            entry.id,
            entry.bookId,
            index,
            row.bucket.name,
            row.accountId,
            row.currency.code,
            row.minor,
            row.bookMinor,
            row.rate?.numerator.toString(),
            row.rate?.denominator.toString(),
          ],
        );
      }
      for (final row in entry.plan.allocations) {
        batch.customStatement(
          '''
          INSERT INTO transaction_splits (transaction_id, book_id, category_id, minor, book_minor)
          VALUES (?, ?, ?, ?, ?)
          ''',
          [entry.id, entry.bookId, row.categoryId, row.minor, row.bookMinor],
        );
      }
    });
    await statements;
  }

  Future<AccountBalance> balance(Account account) async {
    final row = (await db.one(
      '''
      SELECT ${sumSql('e.minor', 'balance')} FROM transaction_entries e
      JOIN transactions t ON t.id = e.transaction_id
      WHERE e.account_id = ? AND t.deleted_at IS NULL
      ''',
      [account.id],
    ))!;
    final raw = sumValue(row, 'balance');
    return (
      account: account,
      minor: account.kind == AccountKind.asset ? raw : -raw,
    );
  }

  Future<BookTotals> totals(
    String bookId, {
    DateTime? start,
    DateTime? end,
  }) async {
    final row = (await db.one(
      '''
      SELECT
        ${sumSql("CASE WHEN e.bucket = 'income' THEN -e.book_minor ELSE 0 END", 'income')},
        ${sumSql("CASE WHEN e.bucket = 'expense' THEN e.book_minor ELSE 0 END", 'expense')}
      FROM transactions t JOIN transaction_entries e ON e.transaction_id = t.id
      WHERE t.book_id = ? AND t.deleted_at IS NULL AND e.bucket IN ('income', 'expense')
        ${start == null ? '' : 'AND t.occurred_at >= ?'}
        ${end == null ? '' : 'AND t.occurred_at < ?'}
      ''',
      [
        bookId,
        if (start != null) start.millisecondsSinceEpoch,
        if (end != null) end.millisecondsSinceEpoch,
      ],
    ))!;
    return (income: sumValue(row, 'income'), expense: sumValue(row, 'expense'));
  }

  Future<Map<int, BookTotals>> totalsByDay(
    String bookId,
    DateTime month,
  ) async {
    final days = DateTime(month.year, month.month + 1, 0).day;
    final ranges = [
      for (var day = 1; day <= days; day++)
        calendarDay(DateTime(month.year, month.month, day)),
    ];
    final byDate = await flowWindows(bookId, ranges);
    return {for (final entry in byDate.entries) entry.key.day: entry.value};
  }

  Future<Map<DateTime, BookTotals>> flowWindows(
    String bookId,
    List<DateRange> ranges,
  ) async {
    if (ranges.isEmpty) return const {};
    final values = List.filled(ranges.length, '(?, ?, ?)').join(', ');
    final rows = await db.rows(
      '''
      WITH days(day, from_time, to_time) AS (VALUES $values)
      SELECT d.day AS position,
        ${sumSql("CASE WHEN e.bucket = 'income' THEN -e.book_minor ELSE 0 END", 'income')},
        ${sumSql("CASE WHEN e.bucket = 'expense' THEN e.book_minor ELSE 0 END", 'expense')}
      FROM days d JOIN transactions t ON t.occurred_at >= d.from_time AND t.occurred_at < d.to_time
      JOIN transaction_entries e ON t.id = e.transaction_id
      WHERE t.book_id = ? AND t.deleted_at IS NULL AND e.bucket IN ('income', 'expense')
      GROUP BY d.day
    ''',
      [
        for (final (index, range) in ranges.indexed) ...[
          index,
          range.start.millisecondsSinceEpoch,
          range.end.millisecondsSinceEpoch,
        ],
        bookId,
      ],
    );
    return {
      for (final row in rows)
        ranges[row.read<int>('position')].start: (
          income: sumValue(row, 'income'),
          expense: sumValue(row, 'expense'),
        ),
    };
  }

  Future<List<String>> checkIntegrity() => db.transaction(() async {
    final checks = <String>[];
    final engine = await db.rows('PRAGMA integrity_check');
    if (engine.length != 1 || engine.first.data.values.single != 'ok') {
      checks.add('sqlite_integrity');
    }
    if ((await db.rows('PRAGMA foreign_key_check')).isNotEmpty) {
      checks.add('foreign_keys');
    }
    final invalid = await db.one('''
      SELECT t.id FROM transactions t LEFT JOIN transaction_entries e ON e.transaction_id = t.id
      GROUP BY t.id HAVING COUNT(e.ordinal) < 2 OR SUM(e.book_minor) <> 0 LIMIT 1
      ''');
    if (invalid != null) checks.add('unbalanced_transaction');

    final split = await db.one('''
      SELECT t.id FROM transactions t
      LEFT JOIN (
        SELECT transaction_id, SUM(minor) AS minor, SUM(book_minor) AS book_minor
        FROM transaction_splits GROUP BY transaction_id
      ) s ON s.transaction_id = t.id
      LEFT JOIN transaction_entries e ON e.transaction_id = t.id AND e.bucket = 'account'
      WHERE (t.kind IN ('expense', 'income', 'refund') AND
        (e.account_id IS NULL OR s.minor IS NULL OR s.minor <> ABS(e.minor) OR s.book_minor <> ABS(e.book_minor)))
        OR (t.kind NOT IN ('expense', 'income', 'refund') AND s.minor IS NOT NULL)
      LIMIT 1
      ''');
    if (split != null) checks.add('invalid_splits');

    final refund = await db.one('''
      SELECT pr.id FROM transactions pr
      JOIN transactions t ON t.original_id = pr.id AND t.deleted_at IS NULL
      JOIN transaction_splits rs ON rs.transaction_id = t.id
      LEFT JOIN transaction_splits ps ON ps.transaction_id = pr.id AND ps.category_id = rs.category_id
      GROUP BY pr.id, rs.category_id
      HAVING pr.kind <> 'expense' OR pr.deleted_at IS NOT NULL OR ps.category_id IS NULL
        OR SUM(rs.minor) > ps.minor OR SUM(rs.book_minor) > ps.book_minor
        OR (SUM(rs.minor) = ps.minor AND SUM(rs.book_minor) <> ps.book_minor)
      LIMIT 1
      ''');
    if (refund != null) checks.add('invalid_refund');

    final version = await db.one('''
      SELECT t.id FROM transactions t LEFT JOIN sync_outbox o
        ON o.transaction_id = t.id AND o.version_id = t.version_id
      WHERE o.sequence IS NULL LIMIT 1
      ''');
    if (version != null) checks.add('missing_transaction_version');
    return checks;
  });

  // Each limb stays well within int64 for a realistically sized ledger.
  static const _base = 1000000000;

  static String sumSql(String expression, String name) =>
      'COALESCE(SUM(($expression) / $_base), 0) AS ${name}_high, '
      'COALESCE(SUM(($expression) % $_base), 0) AS ${name}_low';

  static BigInt sumValue(QueryRow row, String name) =>
      BigInt.from(row.read<int>('${name}_high')) * BigInt.from(_base) +
      BigInt.from(row.read<int>('${name}_low'));

  static Currency _currency(QueryRow row) =>
      Currency(row.read<String>('currency_code'), row.read<int>('scale'));

  static DateTime _utc(int value) =>
      DateTime.fromMillisecondsSinceEpoch(value, isUtc: true);

  static ValuedAllocation _allocation(QueryRow row) => (
    categoryId: row.read<String>('category_id'),
    minor: row.read<int>('minor'),
    bookMinor: row.read<int>('book_minor'),
  );

  static Posting _posting(QueryRow row) {
    final numerator = row.readNullable<String>('rate_numerator');
    return (
      bucket: PostingBucket.values.byName(row.read<String>('bucket')),
      accountId: row.readNullable<String>('account_id'),
      currency: _currency(row),
      minor: row.read<int>('minor'),
      bookMinor: row.read<int>('book_minor'),
      rate: numerator == null
          ? null
          : ExchangeRate(
              BigInt.parse(numerator),
              BigInt.parse(row.read<String>('rate_denominator')),
            ),
    );
  }
}
