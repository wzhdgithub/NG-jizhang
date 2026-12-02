part of 'drift_ledger_repository.dart';

extension LedgerBudgets on DriftLedgerRepository {
  Future<void> saveBudget({
    required String bookId,
    required String? categoryId,
    required DateRange range,
    required int minor,
    required bool monthly,
    required bool rollover,
    BudgetPlan? previous,
  }) => _db.transaction(() async {
    await _book(bookId);
    final start = range.start;
    final end = range.end;
    if (minor <= 0 ||
        !start.isBefore(end) ||
        start != calendarDay(start).start ||
        end != calendarDay(end).start ||
        (monthly && range != calendarMonth(start)) ||
        (!monthly && rollover)) {
      throw const LedgerException(LedgerError.invalidBudget);
    }
    if (previous != null) {
      final saved = await _db.one(
        'SELECT revision FROM budgets WHERE id = ? AND book_id = ?',
        [previous.id, bookId],
      );
      if (saved?.read<int>('revision') != previous.revision) {
        throw const LedgerException(LedgerError.staleVersion);
      }
    }
    if (categoryId != null) {
      final category = (await categoryProfiles(bookId))
          .where((item) => item.category.id == categoryId)
          .firstOrNull;
      if (category == null ||
          category.category.kind != CategoryKind.expense ||
          (category.archived && previous?.categoryId != categoryId)) {
        throw const LedgerException(LedgerError.invalidBudget);
      }
    }
    final id = previous?.id ?? DriftLedgerRepository._uuid.v4();
    if (await _db.one(
          '''
      SELECT id FROM budgets WHERE book_id = ? AND category_id IS NULLIF(?, '') AND monthly = ?
      AND starts_at < ? AND ends_at > ? AND id <> ? LIMIT 1
    ''',
          [
            bookId,
            categoryId ?? '',
            monthly ? 1 : 0,
            end.millisecondsSinceEpoch,
            start.millisecondsSinceEpoch,
            id,
          ],
        ) !=
        null) {
      throw const LedgerException(LedgerError.overlappingBudget);
    }
    await _db.customStatement(
      '''
      INSERT INTO budgets (id, book_id, category_id, starts_at, ends_at, limit_minor, monthly, rollover, revision)
      VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
      ON CONFLICT(id) DO UPDATE SET category_id = excluded.category_id,
        starts_at = excluded.starts_at, ends_at = excluded.ends_at,
        limit_minor = excluded.limit_minor, monthly = excluded.monthly,
        rollover = excluded.rollover, revision = excluded.revision
    ''',
      [
        id,
        bookId,
        categoryId,
        start.millisecondsSinceEpoch,
        end.millisecondsSinceEpoch,
        minor,
        monthly ? 1 : 0,
        rollover ? 1 : 0,
        (previous?.revision ?? 0) + 1,
      ],
    );
  });

  Future<void> deleteBudget(BudgetPlan plan) => _db.transaction(() async {
    final deleted = await _db.customUpdate(
      'DELETE FROM budgets WHERE id = ? AND book_id = ? AND revision = ?',
      variables: [
        Variable(plan.id),
        Variable(plan.bookId),
        Variable(plan.revision),
      ],
    );
    if (deleted != 1) {
      throw const LedgerException(LedgerError.staleVersion);
    }
  });

  Future<List<BudgetStatus>> budgets(String bookId, DateTime today) =>
      _db.transaction(() async {
        await _book(bookId);
        final rows = await _db.rows(
          '''
      SELECT d.*, c.name AS category_name,
        ${LedgerStore.sumSql("CASE WHEN s.category_id IS NULL THEN 0 ELSE $_expenseSplit END", 'actual')}
      FROM budgets d LEFT JOIN categories c ON c.id = d.category_id
      LEFT JOIN transactions t ON t.book_id = d.book_id AND t.deleted_at IS NULL
        AND t.kind IN ('expense', 'refund') AND t.occurred_at >= d.starts_at AND t.occurred_at < d.ends_at
      LEFT JOIN transaction_splits s ON s.transaction_id = t.id AND (
        d.category_id IS NULL OR
        (c.merged_id IS NOT NULL AND s.category_id = d.category_id) OR
        (c.merged_id IS NULL AND EXISTS (
          SELECT 1 FROM categories k LEFT JOIN categories m ON m.id = k.merged_id
          WHERE k.id = s.category_id AND (COALESCE(k.merged_id, k.id) = d.category_id
            OR (CASE WHEN k.merged_id IS NULL THEN k.parent_id ELSE m.parent_id END) = d.category_id)
        ))
      )
      WHERE d.book_id = ? GROUP BY d.id ORDER BY d.starts_at, d.id
    ''',
          [bookId],
        );
        final last = <String?, BudgetStatus>{};
        final result = <BudgetStatus>[];
        final day = calendarDay(today).start;
        for (final row in rows) {
          final plan = _readBudget(row);
          final preceding = plan.monthly ? last[plan.categoryId] : null;
          final carried =
              plan.rollover &&
                  preceding != null &&
                  preceding.plan.range.end == plan.range.start &&
                  preceding.remaining > BigInt.zero
              ? preceding.remaining
              : BigInt.zero;
          final spent = LedgerStore.sumValue(row, 'actual');
          final remaining =
              BigInt.from(plan.minor) +
              carried -
              (spent.isNegative ? BigInt.zero : spent);
          final nextDay = day.isBefore(plan.range.start)
              ? plan.range.start
              : day;
          final daysLeft = civilDays(nextDay, plan.range.end).clamp(0, 9999999);
          final status = (
            plan: plan,
            category: row.readNullable<String>('category_name'),
            spent: spent,
            remaining: remaining,
            carried: carried,
            daysLeft: daysLeft,
            daily: daysLeft == 0 || remaining.isNegative
                ? BigInt.zero
                : remaining ~/ BigInt.from(daysLeft),
          );
          result.add(status);
          if (plan.monthly) last[plan.categoryId] = status;
        }
        return result.reversed.toList();
      });

  static BudgetPlan _readBudget(QueryRow row) => (
    id: row.read<String>('id'),
    bookId: row.read<String>('book_id'),
    categoryId: row.readNullable<String>('category_id'),
    range: (
      start: DateTime.fromMillisecondsSinceEpoch(row.read<int>('starts_at')),
      end: DateTime.fromMillisecondsSinceEpoch(row.read<int>('ends_at')),
    ),
    minor: row.read<int>('limit_minor'),
    monthly: row.read<int>('monthly') == 1,
    rollover: row.read<int>('rollover') == 1,
    revision: row.read<int>('revision'),
  );
}
