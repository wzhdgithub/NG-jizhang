part of 'drift_ledger_repository.dart';

typedef ImportChoice = ({String account, String expense, String income});
typedef ImportCandidate = ({
  ParsedLine line,
  String account,
  String category,
  bool suspected,
});
typedef ImportPreview = ({
  String bookId,
  List<ImportCandidate> candidates,
  Map<int, ImportIssue> issues,
});
typedef ImportCommit = ({int imported, int duplicates});

extension LedgerExchange on DriftLedgerRepository {
  Future<ImportPreview> prepareImport(
    String bookId,
    ImportParseResult parsed,
    ImportChoice choice,
  ) => _db.transaction(() async {
    final catalog = await catalogForBook(bookId);
    final issues = {...parsed.issues};
    final wallets = catalog.walletProfiles.values
        .where(
          (item) =>
              !item.archived && item.account.currency == catalog.book.currency,
        )
        .map((item) => item.account)
        .toList();
    final categories = catalog.categoryProfiles.values
        .where((item) {
          final parent = catalog.categoryProfiles[item.parentId];
          return !item.archived &&
              !item.hidden &&
              parent?.archived != true &&
              parent?.hidden != true;
        })
        .map((item) => item.category)
        .toList();
    final protected = await _importTokens(bookId);
    final candidates = <ImportCandidate>[];
    var minTime = 0;
    var maxTime = 0;
    if (parsed.entries.isNotEmpty) {
      minTime = maxTime = parsed.entries.first.date.millisecondsSinceEpoch;
      for (final line in parsed.entries) {
        final time = line.date.millisecondsSinceEpoch;
        if (time < minTime) minTime = time;
        if (time > maxTime) maxTime = time;
      }
    }
    final old = await _db.rows(
      '''
          SELECT t.id, t.kind, t.occurred_at, t.memo, e.account_id, e.minor
          FROM transactions t JOIN transaction_entries e ON e.transaction_id = t.id AND e.ordinal = 0
          WHERE t.book_id = ? AND t.kind IN ('income','expense') AND t.occurred_at BETWEEN ? AND ?
        ''',
      [bookId, minTime, maxTime],
    );
    final byValue = {
      for (final row in old)
        (
          row.read<int>('occurred_at'),
          row.read<String>('kind'),
          row.read<int>('minor').abs(),
          row.readNullable<String>('memo') ?? '',
          row.readNullable<String>('account_id'),
        ),
    };
    final ids = old.map((row) => row.read<String>('id')).toSet();
    // Exported IDs are stable even if a bill's time was edited after export.
    if (parsed.entries.any((line) => line.exportedId != null)) {
      ids.addAll(
        (await _db.rows('SELECT id FROM transactions WHERE book_id = ?', [
          bookId,
        ])).map((row) => row.read<String>('id')),
      );
    }
    for (final item in parsed.entries) {
      if (protected.contains((item.sourceType, item.sourceKey)) ||
          ids.contains(item.exportedId)) {
        issues[item.row] = ImportIssue.duplicate;
        continue;
      }
      final nameMatches = wallets
          .where((wallet) => wallet.name == item.account)
          .toList();
      final account = nameMatches.length == 1
          ? nameMatches.single
          : wallets.where((wallet) => wallet.id == choice.account).firstOrNull;
      final income = item.kind == TransactionKind.income;
      final kind = income ? CategoryKind.income : CategoryKind.expense;
      final matching = categories
          .where(
            (category) =>
                category.kind == kind && category.name == item.category,
          )
          .toList();
      final fallback = income ? choice.income : choice.expense;
      final category = matching.length == 1
          ? matching.single
          : categories
                .where(
                  (category) =>
                      category.kind == kind && category.id == fallback,
                )
                .firstOrNull;
      if (account == null || category == null) {
        issues[item.row] = ImportIssue.missing;
        continue;
      }
      final suspected = byValue.contains((
        item.date.millisecondsSinceEpoch,
        item.kind.name,
        item.money.minor,
        item.memo,
        account.id,
      ));
      if (suspected) issues[item.row] = ImportIssue.suspected;
      candidates.add((
        line: item,
        account: account.id,
        category: category.id,
        suspected: suspected,
      ));
    }
    return (bookId: bookId, candidates: candidates, issues: issues);
  });

  Future<ImportCommit> commitImport(
    ImportPreview preview, {
    bool includeSuspected = false,
  }) => _db.transaction(() async {
    final current = await _importTokens(preview.bookId);
    final catalog = await catalogForBook(preview.bookId);
    var imported = 0;
    var duplicates = 0;
    for (final candidate in preview.candidates) {
      final item = candidate.line;
      if ((!includeSuspected && candidate.suspected) ||
          !current.add((item.sourceType, item.sourceKey))) {
        duplicates++;
        continue;
      }
      if (item.exportedId != null &&
          await _db.one(
                'SELECT id FROM transactions WHERE book_id = ? AND id = ?',
                [preview.bookId, item.exportedId!],
              ) !=
              null) {
        duplicates++;
        continue;
      }
      final wallet = catalog.walletProfiles[candidate.account];
      final category = catalog.categoryProfiles[candidate.category];
      final parent = catalog.categoryProfiles[category?.parentId];
      if (wallet == null ||
          wallet.archived ||
          wallet.account.currency != item.money.currency ||
          category == null ||
          category.archived ||
          category.hidden ||
          parent?.archived == true ||
          parent?.hidden == true) {
        throw const LedgerException(LedgerError.invalidManagement);
      }
      final account = AccountAmount(candidate.account, item.money);
      final allocation = [
        (categoryId: candidate.category, minor: item.money.minor),
      ];
      await post(
        bookId: preview.bookId,
        draft: item.kind == TransactionKind.income
            ? CashFlow.income(account, allocation)
            : CashFlow.expense(account, allocation),
        occurredAt: item.date,
        memo: item.memo.isEmpty ? null : item.memo,
        source: (type: item.sourceType, key: item.sourceKey),
      );
      imported++;
    }
    return (imported: imported, duplicates: duplicates);
  });

  Future<Set<(String, String)>> _importTokens(String bookId) async => {
    for (final row in await _db.rows(
      """
      SELECT source_type, source_key FROM transaction_sources
      WHERE book_id = ? AND source_type GLOB 'import-*'
    """,
      [bookId],
    ))
      (row.read<String>('source_type'), row.read<String>('source_key')),
  };

  Future<List<List<String>>> csvExportRows(String bookId) =>
      _db.transaction(() async {
        await _book(bookId);
        final rows = await _db.rows(
          '''
      SELECT t.id, t.kind, t.occurred_at, t.memo, e.minor, e.currency_code, c.scale, a.name AS account,
        (SELECT other.name FROM transaction_entries q JOIN accounts other ON other.id = q.account_id
          WHERE q.transaction_id = t.id AND q.ordinal <> 0 LIMIT 1) AS to_account,
        (SELECT k.name FROM transaction_splits s JOIN categories k ON k.id = s.category_id
          WHERE s.transaction_id = t.id ORDER BY s.category_id LIMIT 1) AS category,
        (SELECT COUNT(*) FROM transaction_splits s WHERE s.transaction_id = t.id) AS split_count,
        (SELECT json_group_array(json_object('category', k.name, 'minor', CAST(s.minor AS TEXT)))
          FROM transaction_splits s JOIN categories k ON s.category_id = k.id
          WHERE s.transaction_id = t.id) AS allocations
      FROM transactions t JOIN transaction_entries e ON e.transaction_id = t.id AND e.ordinal = 0
      JOIN currencies c ON e.currency_code = c.code
      LEFT JOIN accounts a ON e.account_id = a.id
      WHERE t.book_id = ? AND t.deleted_at IS NULL ORDER BY t.occurred_at, t.id
    ''',
          [bookId],
        );
        return [
          [
            'accounting_csv_v1',
            'entry_id',
            'occurred_at',
            'kind',
            'amount',
            'currency',
            'account',
            'to_account',
            'category',
            'split_count',
            'splits_minor_json',
            'memo',
          ],
          for (final row in rows)
            [
              '1',
              row.read<String>('id'),
              DateTime.fromMillisecondsSinceEpoch(
                row.read<int>('occurred_at'),
                isUtc: true,
              ).toIso8601String(),
              row.read<String>('kind'),
              Money(
                Currency(
                  row.read<String>('currency_code'),
                  row.read<int>('scale'),
                ),
                row.read<int>('minor').abs(),
              ).toDecimal(),
              row.read<String>('currency_code'),
              spreadsheetCell(row.readNullable<String>('account') ?? ''),
              spreadsheetCell(row.readNullable<String>('to_account') ?? ''),
              spreadsheetCell(row.readNullable<String>('category') ?? ''),
              row.read<int>('split_count').toString(),
              row.read<String>('allocations'),
              spreadsheetCell(row.readNullable<String>('memo') ?? ''),
            ],
        ];
      });
}
