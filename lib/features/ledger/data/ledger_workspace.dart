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
  Map<String, CategoryProfile> categoryProfiles,
  Map<String, WalletProfile> walletProfiles,
});

extension LedgerWorkspace on DriftLedgerRepository {
  /// Selects the existing ledger or provisions the first usable catalog atomically.
  Future<LedgerCatalog> openCatalog(
    CatalogSeed seed, {
    List<WalletType>? initialWalletTypes,
  }) => _db.transaction(() async {
    final existing = await _db.one('''
          SELECT id FROM books
          ORDER BY id = (SELECT book_id FROM active_book WHERE slot = 1) DESC, rowid LIMIT 1
        ''');
    if (existing != null) return catalogForBook(existing.read<String>('id'));
    final book = await createBook(seed.name, seed.currency);
    await seedBook(book, seed, initialWalletTypes);
    await activateBook(book.id);
    return catalogForBook(book.id);
  });

  Future<void> createManagedBook({
    required String name,
    required Currency currency,
    required BookPurpose purpose,
    required LedgerDecoration decoration,
    required CatalogSeed seed,
    required List<WalletType> walletTypes,
  }) => _db.transaction(() async {
    final book = await saveBook(
      name: name,
      currency: currency,
      purpose: purpose,
      decoration: decoration,
    );
    await seedBook(book, seed, walletTypes);
    await activateBook(book.id);
  });

  Future<void> seedBook(
    Book book,
    CatalogSeed seed,
    List<WalletType>? walletTypes,
  ) => _db.transaction(() async {
    for (final (index, initial) in seed.accounts.indexed) {
      if (walletTypes == null) {
        await createAccount(
          bookId: book.id,
          name: initial.name,
          currency: book.currency,
          kind: initial.kind,
        );
      } else {
        await saveWallet(
          bookId: book.id,
          currency: book.currency,
          occurredAt: _clock(),
          settings: WalletSettings(
            name: initial.name,
            type: walletTypes[index],
          ),
        );
      }
    }
    for (final category in seed.categories) {
      await createCategory(
        bookId: book.id,
        name: category.name,
        kind: category.kind,
      );
    }
  });

  Future<LedgerCatalog> catalogForBook(String bookId) =>
      _db.transaction(() async {
        final categories = await categoryProfiles(bookId);
        final accounts = await wallets(bookId);
        return (
          book: await _book(bookId),
          accounts: accounts.map((item) => item.account).toList(),
          categories: {
            for (final item in categories) item.category.id: item.category,
          },
          categoryProfiles: {
            for (final item in categories) item.category.id: item,
          },
          walletProfiles: {for (final item in accounts) item.account.id: item},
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
