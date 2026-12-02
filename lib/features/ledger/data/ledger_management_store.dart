part of 'drift_ledger_repository.dart';

extension LedgerManagementStore on DriftLedgerRepository {
  Future<List<int>> creditReminderDays() async {
    final rows = await _db.rows('''
      SELECT DISTINCT payment_day FROM accounts
      WHERE archived = 0 AND reminder = 1 AND payment_day IS NOT NULL
    ''');
    return rows.map((row) => row.read<int>('payment_day')).toList();
  }

  Future<List<BookProfile>> bookProfiles() async {
    final rows = await _db.rows('''
      SELECT b.*, c.scale FROM books b JOIN currencies c ON c.code = b.currency_code
      ORDER BY b.rowid
    ''');
    return [
      for (final row in rows)
        (
          book: (
            id: row.read<String>('id'),
            name: row.read<String>('name'),
            currency: Currency(
              row.read<String>('currency_code'),
              row.read<int>('scale'),
            ),
          ),
          purpose: BookPurpose.values.byName(row.read<String>('purpose')),
          decoration: _readDecoration(row),
        ),
    ];
  }

  Future<Book> saveBook({
    String? id,
    required String name,
    required Currency currency,
    required BookPurpose purpose,
    required LedgerDecoration decoration,
  }) => _db.transaction(() async {
    final book = id == null
        ? await createBook(name, currency)
        : await _book(id);
    if (book.currency != currency) {
      throw const LedgerException(LedgerError.invalidManagement);
    }
    await _db.customStatement(
      'UPDATE books SET name = ?, purpose = ?, symbol = ?, tint = ? WHERE id = ?',
      [
        DriftLedgerRepository._requiredText(name),
        purpose.name,
        decoration.symbol.name,
        decoration.tint.name,
        book.id,
      ],
    );
    return _book(book.id);
  });

  Future<void> activateBook(String bookId) => _db.transaction(() async {
    await _book(bookId);
    await _db.customStatement(
      '''
      INSERT INTO active_book (slot, book_id) VALUES (1, ?)
      ON CONFLICT(slot) DO UPDATE SET book_id = excluded.book_id
    ''',
      [bookId],
    );
  });

  Future<List<WalletProfile>> wallets(String bookId) async {
    final rows = await _db.rows(
      '''
      SELECT a.*, c.scale FROM accounts a JOIN currencies c ON c.code = a.currency_code
      WHERE a.book_id = ? ORDER BY a.archived, a.rowid
    ''',
      [bookId],
    );
    return rows.map(_readWallet).toList();
  }

  Future<WalletProfile> wallet(String id) async {
    final row = await _db.one(
      '''
      SELECT a.*, c.scale FROM accounts a JOIN currencies c ON c.code = a.currency_code
      WHERE a.id = ?
    ''',
      [id],
    );
    if (row == null) throw const LedgerException(LedgerError.unknownAccount);
    return _readWallet(row);
  }

  Future<WalletProfile> saveWallet({
    required String bookId,
    String? id,
    required Currency currency,
    required WalletSettings settings,
    Money? opening,
    required DateTime occurredAt,
  }) => _db.transaction(() async {
    settings.validate();
    final prior = id == null ? null : await wallet(id);
    final Account account;
    if (prior == null) {
      account = await createAccount(
        bookId: bookId,
        name: settings.name,
        currency: currency,
        kind: settings.type.side,
      );
    } else {
      account = prior.account;
      if (account.bookId != bookId ||
          account.currency != currency ||
          account.kind != settings.type.side ||
          opening != null) {
        throw const LedgerException(LedgerError.invalidManagement);
      }
    }
    final book = await _book(bookId);
    if (opening != null && opening.currency != currency) {
      throw const LedgerException(LedgerError.wrongCurrency);
    }
    await _db.customStatement(
      '''
      UPDATE accounts SET name = ?, wallet_type = ?, archived = ?, limit_minor = ?,
      statement_day = ?, payment_day = ?, reminder = ?, valuation_rate = ? WHERE id = ?
    ''',
      [
        DriftLedgerRepository._requiredText(settings.name),
        settings.type.name,
        settings.archived ? 1 : 0,
        settings.limitMinor,
        settings.statementDay,
        settings.paymentDay,
        settings.reminder ? 1 : 0,
        _encodeRate(settings.valuationRate),
        account.id,
      ],
    );
    if (opening != null && opening.minor != 0) {
      await post(
        bookId: bookId,
        occurredAt: occurredAt,
        draft: BalanceEntry.opening(
          AccountAmount(
            account.id,
            opening,
            rate: book.currency == currency ? null : settings.valuationRate,
          ),
        ),
      );
    }
    return wallet(account.id);
  });

  Future<LedgerTransaction?> calibrateWallet({
    required String id,
    required Money target,
    required DateTime occurredAt,
    String? memo,
  }) => _db.transaction(() async {
    final selected = await wallet(id);
    if (selected.archived || selected.account.currency != target.currency) {
      throw const LedgerException(LedgerError.invalidManagement);
    }
    final book = await _book(selected.account.bookId);
    final balance = await _store.balance(selected.account);
    final difference = checkedMinor(BigInt.from(target.minor) - balance.minor);
    if (difference == 0) return null;
    return post(
      bookId: book.id,
      occurredAt: occurredAt,
      memo: memo,
      draft: BalanceEntry.adjustment(
        AccountAmount(
          id,
          Money(target.currency, difference),
          rate: target.currency == book.currency
              ? null
              : selected.valuationRate,
        ),
      ),
    );
  });

  Future<List<CategoryProfile>> categoryProfiles(String bookId) async {
    final rows = await _db.rows(
      '''
      SELECT * FROM categories WHERE book_id = ? ORDER BY position, rowid
    ''',
      [bookId],
    );
    return [for (final row in rows) _readCategory(row)];
  }

  Future<CategoryProfile> saveCategory({
    required String bookId,
    String? id,
    required String name,
    required CategoryKind kind,
    String? parentId,
    required int position,
    required bool hidden,
    required bool archived,
    required LedgerDecoration decoration,
  }) => _db.transaction(() async {
    final profiles = {
      for (final item in await categoryProfiles(bookId)) item.category.id: item,
    };
    final current = id == null ? null : profiles[id];
    final parent = profiles[parentId];
    final hasChildren = profiles.values.any(
      (item) => id != null && item.parentId == id,
    );
    if ((id != null &&
            (current == null ||
                current.category.kind != kind ||
                current.mergedId != null)) ||
        (parentId != null &&
            (hasChildren ||
                parentId == id ||
                parent == null ||
                parent.category.kind != kind ||
                parent.parentId != null ||
                (parent.archived && current?.parentId != parentId) ||
                parent.mergedId != null))) {
      throw const LedgerException(LedgerError.invalidManagement);
    }
    final category =
        current?.category ??
        await createCategory(bookId: bookId, name: name, kind: kind);
    await _db.customStatement(
      '''
      UPDATE categories SET name = ?, parent_id = ?, position = ?, hidden = ?,
      archived = ?, symbol = ?, tint = ? WHERE id = ?
    ''',
      [
        DriftLedgerRepository._requiredText(name),
        parentId,
        position,
        hidden ? 1 : 0,
        archived ? 1 : 0,
        decoration.symbol.name,
        decoration.tint.name,
        category.id,
      ],
    );
    return _readCategory(
      (await _db.one('SELECT * FROM categories WHERE id = ?', [category.id]))!,
    );
  });

  /// Keep the original allocation and refund IDs intact while grouping their history.
  Future<void> mergeCategories(
    String bookId,
    String from,
    String into,
  ) => _db.transaction(() async {
    final profiles = {
      for (final item in await categoryProfiles(bookId)) item.category.id: item,
    };
    final source = profiles[from];
    final target = profiles[into];
    if (source == null ||
        target == null ||
        from == into ||
        source.category.kind != target.category.kind ||
        source.mergedId != null ||
        target.mergedId != null ||
        target.archived ||
        target.parentId == from ||
        (target.parentId != null &&
            profiles.values.any((item) => item.parentId == from))) {
      throw const LedgerException(LedgerError.invalidManagement);
    }
    await _db.customStatement(
      'UPDATE categories SET parent_id = ? WHERE book_id = ? AND parent_id = ?',
      [into, bookId, from],
    );
    await _db.customStatement(
      'UPDATE categories SET merged_id = ?, archived = 1 WHERE book_id = ? AND (id = ? OR merged_id = ?)',
      [into, bookId, from, from],
    );
  });

  Future<void> removeCategory(String bookId, String id) =>
      _db.transaction(() async {
        final item = await _db.one(
          'SELECT id FROM categories WHERE book_id = ? AND id = ?',
          [bookId, id],
        );
        if (item == null) {
          throw const LedgerException(LedgerError.invalidManagement);
        }
        final inUse = await _db.one(
          '''
      SELECT 1 AS used
      WHERE EXISTS (SELECT 1 FROM transaction_splits WHERE category_id = ?)
        OR EXISTS (SELECT 1 FROM categories WHERE parent_id = ? OR merged_id = ?)
        OR EXISTS (
          SELECT 1 FROM transactions t JOIN sync_outbox o ON t.id = o.transaction_id
          JOIN json_each(o.payload, '\$.splits') s
          WHERE t.book_id = ? AND json_extract(s.value, '\$.categoryId') = ?
        )
        ${_db.schemaVersion >= 5 ? 'OR EXISTS (SELECT 1 FROM budgets WHERE book_id = ? AND category_id = ?)' : ''}
        ${_db.schemaVersion >= 6 ? '''
        OR EXISTS (
          SELECT 1 FROM entry_templates p JOIN json_each(p.payload, '\$.allocations') a
          WHERE p.book_id = ? AND json_extract(a.value, '\$[0]') = ?
        ) OR EXISTS (
          SELECT 1 FROM recurring_rules p JOIN json_each(p.payload, '\$.allocations') a
          WHERE p.book_id = ? AND json_extract(a.value, '\$[0]') = ?
        )
        ''' : ''}
    ''',
          [
            id,
            id,
            id,
            bookId,
            id,
            if (_db.schemaVersion >= 5) ...[bookId, id],
            if (_db.schemaVersion >= 6) ...[bookId, id, bookId, id],
          ],
        );
        if (inUse == null) {
          await _db.customStatement(
            'DELETE FROM categories WHERE book_id = ? AND id = ?',
            [bookId, id],
          );
        } else {
          await _db.customStatement(
            'UPDATE categories SET archived = 1 WHERE book_id = ? AND id = ?',
            [bookId, id],
          );
        }
      });

  Future<List<LedgerTag>> tags(String bookId) async => (await _db.rows(
    'SELECT * FROM tags WHERE book_id = ? ORDER BY archived, name',
    [bookId],
  )).map(_readTag).toList();

  Future<LedgerTag> saveTag(
    String bookId,
    String name, {
    String? id,
    bool archived = false,
  }) => _db.transaction(() async {
    await _book(bookId);
    final label = DriftLedgerRepository._requiredText(name);
    final tagId = id ?? DriftLedgerRepository._uuid.v4();
    if (id == null) {
      await _db.customStatement(
        'INSERT INTO tags (id, book_id, name, archived) VALUES (?, ?, ?, ?)',
        [tagId, bookId, label, archived ? 1 : 0],
      );
    } else {
      if (await _db.one('SELECT id FROM tags WHERE book_id = ? AND id = ?', [
            bookId,
            id,
          ]) ==
          null) {
        throw const LedgerException(LedgerError.invalidManagement);
      }
      await _db.customStatement(
        'UPDATE tags SET name = ?, archived = ? WHERE book_id = ? AND id = ?',
        [label, archived ? 1 : 0, bookId, id],
      );
    }
    return (id: tagId, bookId: bookId, name: label, archived: archived);
  });

  Future<void> removeTag(String bookId, String id) => _db.transaction(() async {
    final linked = await _db.one(
      '''
      SELECT 1 AS used
      WHERE EXISTS (SELECT 1 FROM transaction_tags WHERE book_id = ? AND tag_id = ?)
        OR EXISTS (
          SELECT 1 FROM transactions t JOIN sync_outbox o ON t.id = o.transaction_id
          JOIN json_each(o.payload, '\$.tags') g
          WHERE t.book_id = ? AND json_extract(g.value, '\$.id') = ?
        )
      ''',
      [bookId, id, bookId, id],
    );
    if (linked == null) {
      await _db.customStatement(
        'DELETE FROM tags WHERE book_id = ? AND id = ?',
        [bookId, id],
      );
    } else {
      await _db.customStatement(
        'UPDATE tags SET archived = 1 WHERE book_id = ? AND id = ?',
        [bookId, id],
      );
    }
  });

  Future<List<LedgerTag>> tagsForEntry(String id) async => (await _db.rows(
    '''
        SELECT g.* FROM transaction_tags x JOIN tags g ON x.tag_id = g.id
        WHERE x.transaction_id = ? ORDER BY g.name
      ''',
    [id],
  )).map(_readTag).toList();

  Future<LedgerTransaction> setEntryTags(
    EntrySelection selection,
    Set<String> ids,
  ) => _db.transaction(() async {
    final entry = await _expected(
      selection.id,
      selection.version,
      deleted: false,
    );
    final previous = await tagsForEntry(entry.id);
    final allowed = {
      for (final tag in await tags(entry.bookId))
        if (!tag.archived || previous.any((item) => item.id == tag.id)) tag.id,
    };
    if (!allowed.containsAll(ids)) {
      throw const LedgerException(LedgerError.invalidManagement);
    }
    if (previous.length == ids.length &&
        previous.every((tag) => ids.contains(tag.id))) {
      return entry;
    }
    await _db.customStatement(
      'DELETE FROM transaction_tags WHERE transaction_id = ?',
      [entry.id],
    );
    for (final tag in ids) {
      await _db.customStatement(
        'INSERT INTO transaction_tags (book_id, transaction_id, tag_id) VALUES (?, ?, ?)',
        [entry.bookId, entry.id, tag],
      );
    }
    return _mutate(
      entry,
      await _book(entry.bookId),
      plan: entry.plan,
      occurredAt: entry.occurredAt,
      memo: entry.memo,
      deletedAt: null,
      rewriteEntries: false,
    );
  });

  static WalletProfile _readWallet(QueryRow row) => (
    account: (
      id: row.read<String>('id'),
      bookId: row.read<String>('book_id'),
      name: row.read<String>('name'),
      currency: Currency(
        row.read<String>('currency_code'),
        row.read<int>('scale'),
      ),
      kind: AccountKind.values.byName(row.read<String>('kind')),
    ),
    type: WalletType.values.byName(row.read<String>('wallet_type')),
    archived: row.read<int>('archived') == 1,
    limitMinor: row.readNullable<int>('limit_minor'),
    statementDay: row.readNullable<int>('statement_day'),
    paymentDay: row.readNullable<int>('payment_day'),
    reminder: row.read<int>('reminder') == 1,
    valuationRate: _readRate(row.readNullable<String>('valuation_rate')),
  );

  static CategoryProfile _readCategory(QueryRow row) => (
    category: (
      id: row.read<String>('id'),
      bookId: row.read<String>('book_id'),
      name: row.read<String>('name'),
      kind: CategoryKind.values.byName(row.read<String>('kind')),
    ),
    decoration: _readDecoration(row),
    parentId: row.readNullable<String>('parent_id'),
    mergedId: row.readNullable<String>('merged_id'),
    position: row.read<int>('position'),
    hidden: row.read<int>('hidden') == 1,
    archived: row.read<int>('archived') == 1,
  );

  static LedgerTag _readTag(QueryRow row) => (
    id: row.read<String>('id'),
    bookId: row.read<String>('book_id'),
    name: row.read<String>('name'),
    archived: row.read<int>('archived') == 1,
  );

  static LedgerDecoration _readDecoration(QueryRow row) => (
    symbol: LedgerSymbol.values.byName(row.read<String>('symbol')),
    tint: LedgerTint.values.byName(row.read<String>('tint')),
  );

  static String? _encodeRate(ExchangeRate? rate) =>
      rate == null ? null : '${rate.numerator}/${rate.denominator}';

  static ExchangeRate? _readRate(String? value) {
    if (value == null) return null;
    final pieces = value.split('/');
    return ExchangeRate(BigInt.parse(pieces.first), BigInt.parse(pieces.last));
  }
}
