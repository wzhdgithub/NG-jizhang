part of 'drift_ledger_repository.dart';

typedef CatalogSeed = ({
  String name,
  Currency currency,
  List<({String name, AccountKind kind})> accounts,
  List<({String name, CategoryKind kind})> categories,
});

typedef LedgerCatalog = ({
  Book book,
  List<Account> accounts,
  Map<String, Category> categories,
});

extension LedgerWorkspace on DriftLedgerRepository {
  /// Selects the existing ledger or provisions the first usable catalog atomically.
  Future<LedgerCatalog> openCatalog(CatalogSeed seed) =>
      _db.transaction(() async {
        final existing = await _db.one(
          'SELECT id FROM books ORDER BY rowid LIMIT 1',
        );
        final book = existing == null
            ? await createBook(seed.name, seed.currency)
            : await _book(existing.read<String>('id'));
        if (existing == null) {
          for (final account in seed.accounts) {
            await createAccount(
              bookId: book.id,
              name: account.name,
              currency: book.currency,
              kind: account.kind,
            );
          }
          for (final category in seed.categories) {
            await createCategory(
              bookId: book.id,
              name: category.name,
              kind: category.kind,
            );
          }
        }
        final accounts = await _db.rows(
          '''
      SELECT a.*, c.scale FROM accounts a JOIN currencies c ON c.code = a.currency_code
      WHERE a.book_id = ? ORDER BY a.rowid
      ''',
          [book.id],
        );
        return (
          book: book,
          accounts: [
            for (final row in accounts)
              (
                id: row.read<String>('id'),
                bookId: book.id,
                name: row.read<String>('name'),
                currency: Currency(
                  row.read<String>('currency_code'),
                  row.read<int>('scale'),
                ),
                kind: AccountKind.values.byName(row.read<String>('kind')),
              ),
          ],
          categories: await _store.categories(book.id),
        );
      });

  Future<String?> readEntryDraft(String bookId, String scope) async =>
      (await _db.one(
        'SELECT payload FROM entry_drafts WHERE book_id = ? AND scope = ?',
        [bookId, scope],
      ))?.read<String>('payload');

  Future<void> writeEntryDraft(String bookId, String scope, String payload) =>
      _db.customStatement(
        '''
        INSERT INTO entry_drafts (book_id, scope, payload) VALUES (?, ?, ?)
        ON CONFLICT(book_id, scope) DO UPDATE SET payload = excluded.payload
        ''',
        [bookId, scope, payload],
      );

  Future<void> clearEntryDraft(String bookId, String scope) =>
      _db.customStatement(
        'DELETE FROM entry_drafts WHERE book_id = ? AND scope = ?',
        [bookId, scope],
      );

  /// Commits the bill, its outbox operation, and the draft removal together.
  Future<LedgerTransaction> commitEntryDraft({
    required String bookId,
    required String scope,
    required LedgerDraft draft,
    required DateTime occurredAt,
    required String attemptId,
    String? memo,
    String? existingId,
    String? expectedVersion,
  }) => _db.transaction(() async {
    final LedgerTransaction saved;
    if (existingId == null) {
      saved = await post(
        bookId: bookId,
        draft: draft,
        occurredAt: occurredAt,
        memo: memo,
        source: (type: 'entry-editor', key: attemptId),
      );
    } else {
      final entry = await _entry(existingId);
      if (entry.bookId != bookId) {
        throw const LedgerException(LedgerError.wrongBook);
      }
      saved = await replace(
        id: existingId,
        expectedVersion: expectedVersion!,
        draft: draft,
        occurredAt: occurredAt,
        memo: memo,
      );
    }
    await clearEntryDraft(bookId, scope);
    return saved;
  });

  Future<Map<String, int>> refundCapacity(
    String originalId, {
    String? excluding,
  }) => _db.transaction(() async {
    final original = await _entry(originalId);
    if (original.deletedAt != null ||
        original.plan.kind != TransactionKind.expense) {
      throw const LedgerException(LedgerError.invalidRefund);
    }
    final remaining = {
      for (final split in original.plan.allocations)
        split.categoryId: split.minor,
    };
    for (final refund in await _store.activeRefunds(
      originalId,
      excluding ?? '',
    )) {
      remaining.update(refund.categoryId, (value) => value - refund.minor);
    }
    return remaining;
  });
}
