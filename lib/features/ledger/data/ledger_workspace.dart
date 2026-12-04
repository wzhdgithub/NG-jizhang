part of 'drift_ledger_repository.dart';

typedef CatalogSeed = ({
  String name,
  Currency currency,
  List<({String name, AccountKind kind})> accounts,
  List<CategoryPreset> categories,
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
    await addCategoryPresets(book.id, seed.categories);
  });

  Future<int> addCategoryPresets(
    String bookId,
    List<CategoryPreset> presets,
  ) => _db.transaction(() async {
    await _book(bookId);
    final groups = <(CategoryKind, String?), List<CategoryProfile>>{};
    for (final existing in await categoryProfiles(bookId)) {
      groups
          .putIfAbsent((existing.category.kind, existing.parentId), () => [])
          .add(existing);
    }
    final added = <CategoryProfile>[];

    CategoryProfile? add(
      CategoryPreset preset,
      PresetCategoryName label, {
      String? parentId,
    }) {
      final peers = groups.putIfAbsent((preset.kind, parentId), () => []);
      final names = {label.name.toLowerCase(), label.alternate.toLowerCase()};
      final matches = peers
          .where(
            (item) => names.contains(item.category.name.trim().toLowerCase()),
          )
          .toList();
      if (matches.isNotEmpty) {
        // An ambiguous match cannot safely be used as a parent.
        return matches.length == 1 ? matches.single : null;
      }
      final profile = (
        category: (
          id: DriftLedgerRepository._uuid.v4(),
          bookId: bookId,
          name: DriftLedgerRepository._requiredText(label.name),
          kind: preset.kind,
        ),
        parentId: parentId,
        mergedId: null as String?,
        position: peers.lastOrNull?.position ?? 0,
        hidden: false,
        archived: false,
        decoration: preset.decoration,
      );
      peers.add(profile);
      added.add(profile);
      return profile;
    }

    for (final preset in presets) {
      final root = add(preset, preset.label);
      if (root == null ||
          root.hidden ||
          root.archived ||
          root.mergedId != null) {
        continue;
      }
      for (final child in preset.children) {
        add(preset, child, parentId: root.category.id);
      }
    }
    if (added.isNotEmpty) {
      // Groups were checked in memory. Insert parents before their children.
      await _db.batch((batch) {
        for (final item in added) {
          batch.customStatement(
            '''
            INSERT INTO categories (id, book_id, name, kind, parent_id, position, symbol, tint)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?)
          ''',
            [
              item.category.id,
              bookId,
              item.category.name,
              item.category.kind.name,
              item.parentId,
              item.position,
              item.decoration.symbol.name,
              item.decoration.tint.name,
            ],
          );
        }
      });
    }
    return added.length;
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
    String? captureKey,
  }) => _db.transaction(() async {
    final inbox = CaptureInbox(_db);
    if (captureKey != null) {
      if (existingId != null ||
          (draft is CashFlow &&
              draft.account.amount.currency != captureCurrency) ||
          (draft is Transfer &&
              (draft.from.amount.currency != captureCurrency ||
                  draft.to.amount.currency != captureCurrency)) ||
          (draft is! CashFlow && draft is! Transfer && draft is! Refund) ||
          await inbox.pending(captureKey) == null) {
        throw const LedgerException(LedgerError.staleVersion);
      }
      if (await _db.one(
            'SELECT transaction_id FROM transaction_sources WHERE source_type = ? AND source_key = ? LIMIT 1',
            [captureSourceType, captureKey],
          ) !=
          null) {
        throw const LedgerException(LedgerError.sourceConflict);
      }
    }
    final LedgerTransaction saved;
    if (existingId == null) {
      saved = await post(
        bookId: bookId,
        draft: draft,
        occurredAt: occurredAt,
        memo: memo,
        source: captureKey == null
            ? (type: 'entry-editor', key: attemptId)
            : (type: captureSourceType, key: captureKey),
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
    if (captureKey != null) {
      final candidate = await inbox.pending(captureKey);
      final hints = await inbox.hints(captureKey);
      final merchant = hints?.merchant;
      if (candidate?.source == CaptureSource.ocr &&
          merchant != null &&
          draft is CashFlow) {
        await inbox.remember(bookId, merchant, draft, hints?.account);
      }
      await inbox.finish(captureKey, confirmed: true);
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
