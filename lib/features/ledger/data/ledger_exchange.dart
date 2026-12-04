part of 'drift_ledger_repository.dart';

typedef ImportChoice = ({String account, String expense, String income});

enum ImportStrategy { review, overwrite, skip, keepBoth }

typedef ImportMatch = ({
  String id,
  String version,
  bool deleted,
  DateTime date,
  TransactionKind kind,
  int minor,
  String memo,
  String account,
  String category,
});
typedef ImportDecision = ({ImportStrategy strategy, String? target});
typedef ImportCandidate = ({
  ParsedLine line,
  String account,
  String category,
  List<ImportMatch> matches,
  bool missingCatalog,
  bool suspected,
  bool repeated,
});
typedef ImportPreview = ({
  String bookId,
  ImportChoice choice,
  List<ImportCandidate> candidates,
  Map<int, ImportIssue> issues,
});
typedef ImportCommit = ({
  int imported,
  int overwritten,
  int duplicates,
  Map<int, LedgerError> failures,
});

final class ImportCanceled implements Exception {
  const ImportCanceled();
}

extension LedgerExchange on DriftLedgerRepository {
  Future<ImportPreview> prepareImport(
    String bookId,
    ImportParseResult parsed,
    ImportChoice choice,
  ) => _db.transaction(() async {
    final catalog = await catalogForBook(bookId);
    final issues = {...parsed.issues};
    final availableTags = (await tags(bookId))
        .where((tag) => !tag.archived)
        .map((tag) => tag.name)
        .toSet();
    final candidates = <ImportCandidate>[];
    final lines = [...parsed.entries, ...parsed.repeated];
    final repeated = parsed.repeated.map((item) => item.row).toSet();
    final byId = <String, ImportMatch>{};
    final bySource = <(String, String), ImportMatch>{};
    final byValue = <(int, TransactionKind, int), List<ImportMatch>>{};
    final rows = lines.isEmpty
        ? const <QueryRow>[]
        : await _db.rows(
            '''
      SELECT t.id, t.version_id, t.kind, t.occurred_at, t.memo, t.deleted_at,
        e.minor, a.name AS account, s.source_type, s.source_key,
        (SELECT k.name FROM transaction_splits q JOIN categories k ON k.id = q.category_id
         WHERE q.transaction_id = t.id LIMIT 1) AS category
      FROM transactions t
      JOIN transaction_entries e ON e.transaction_id = t.id AND e.ordinal = 0
      LEFT JOIN accounts a ON a.id = e.account_id
      LEFT JOIN transaction_sources s ON s.transaction_id = t.id
      WHERE t.book_id = ?
      ''',
            [bookId],
          );
    for (final row in rows) {
      final time = row.read<int>('occurred_at');
      final kind = TransactionKind.values.byName(row.read<String>('kind'));
      final match = (
        id: row.read<String>('id'),
        version: row.read<String>('version_id'),
        deleted: row.readNullable<int>('deleted_at') != null,
        date: DateTime.fromMillisecondsSinceEpoch(time),
        kind: kind,
        minor: row.read<int>('minor').abs(),
        memo: row.readNullable<String>('memo') ?? '',
        account: row.readNullable<String>('account') ?? '',
        category: row.readNullable<String>('category') ?? '',
      );
      byId[match.id] = match;
      final source = row.readNullable<String>('source_type');
      final key = row.readNullable<String>('source_key');
      if (source != null && key != null) bySource[(source, key)] = match;
      if (!match.deleted) {
        byValue
            .putIfAbsent((time ~/ 60000, kind, match.minor), () => [])
            .add(match);
      }
    }
    for (final item in lines) {
      final exact =
          byId[item.exportedId] ?? bySource[(item.sourceType, item.sourceKey)];
      final historic = bySource[(item.sourceType, item.legacyKey ?? '')];
      final similar =
          byValue[(
            item.date.millisecondsSinceEpoch ~/ 60000,
            item.kind,
            item.money.minor.abs(),
          )] ??
          const <ImportMatch>[];
      final matches = exact != null
          ? [exact]
          : [
              ?historic,
              for (final match in similar)
                if (match.id != historic?.id &&
                    (item.account == null || item.account == match.account) &&
                    (item.category == null ||
                        item.category == match.category ||
                        item.subcategory == match.category) &&
                    ((item.memo.isNotEmpty && match.memo == item.memo) ||
                        (item.account != null &&
                            item.category != null &&
                            match.memo == item.memo)))
                  match,
            ];
      final kind = item.kind == TransactionKind.income
          ? CategoryKind.income
          : CategoryKind.expense;
      final account = item.account == null
          ? choice.account
          : catalog.walletProfiles.values
                    .where(
                      (wallet) =>
                          !wallet.archived &&
                          wallet.account.name == item.account &&
                          wallet.account.currency == item.money.currency,
                    )
                    .singleOrNull
                    ?.account
                    .id ??
                '';
      final preferred = item.subcategory ?? item.category;
      final category = preferred == null
          ? (kind == CategoryKind.income ? choice.income : choice.expense)
          : catalog.categoryProfiles.values
                    .where(
                      (entry) =>
                          !entry.archived &&
                          !entry.hidden &&
                          entry.category.kind == kind &&
                          entry.category.name == preferred &&
                          (item.subcategory == null ||
                              catalog.categories[entry.parentId]?.name ==
                                  item.category),
                    )
                    .singleOrNull
                    ?.category
                    .id ??
                '';
      final needsCategory =
          item.kind == TransactionKind.expense ||
          item.kind == TransactionKind.income;
      final missingCatalog =
          ((item.kind != TransactionKind.refund ||
                  item.reimbursement == 'receipt') &&
              account.isEmpty) ||
          (needsCategory && item.splits.isEmpty && category.isEmpty) ||
          (item.tags != null && !availableTags.containsAll(item.tags!));
      if (exact != null || repeated.contains(item.row)) {
        issues[item.row] = exact?.deleted == true
            ? ImportIssue.deleted
            : ImportIssue.duplicate;
      } else if (matches.isNotEmpty) {
        issues[item.row] = ImportIssue.suspected;
      } else if (missingCatalog) {
        issues[item.row] = ImportIssue.missing;
      }
      candidates.add((
        line: item,
        account: account,
        category: category,
        matches: matches,
        missingCatalog: missingCatalog,
        suspected: matches.isNotEmpty || repeated.contains(item.row),
        repeated: repeated.contains(item.row),
      ));
    }
    return (
      bookId: bookId,
      choice: choice,
      candidates: candidates,
      issues: issues,
    );
  });

  Future<ImportCommit> commitImport(
    ImportPreview preview, {
    bool includeSuspected = false,
    ImportStrategy strategy = ImportStrategy.skip,
    Map<int, ImportDecision> decisions = const {},
    bool createMissing = false,
    bool Function()? canceled,
    void Function(int, int)? progress,
  }) => _db.transaction(() async {
    var imported = 0;
    var overwritten = 0;
    var duplicates = 0;
    final failures = <int, LedgerError>{};
    final ordered = [
      ...preview.candidates.where(
        (item) => item.line.kind != TransactionKind.refund,
      ),
      ...preview.candidates.where(
        (item) => item.line.kind == TransactionKind.refund,
      ),
    ];
    final resolved = <String, String>{};
    for (final (index, candidate) in ordered.indexed) {
      if (canceled?.call() == true) throw const ImportCanceled();
      final item = candidate.line;
      final decision = decisions[item.row];
      final action =
          decision?.strategy ??
          (includeSuspected ? ImportStrategy.keepBoth : strategy);
      try {
        final outcome = await _db.transaction(() async {
          final source = await _findImportSource(
            preview.bookId,
            item.sourceType,
            item.sourceKey,
          );
          final otherwise = item.exportedId == null
              ? null
              : await find(item.exportedId!);
          final existing =
              source ??
              (otherwise?.bookId == preview.bookId ? otherwise : null);
          final known =
              candidate.suspected || existing != null || candidate.repeated;
          if (known &&
              (action == ImportStrategy.skip ||
                  action == ImportStrategy.review)) {
            return (
              entry: existing,
              result: action == ImportStrategy.review ? -1 : 0,
            );
          }
          LedgerTransaction? target;
          if (known && action == ImportStrategy.overwrite) {
            final selected =
                decision?.target ?? candidate.matches.singleOrNull?.id;
            final match = candidate.matches
                .where((item) => item.id == selected)
                .firstOrNull;
            if (match == null) {
              throw const LedgerException(LedgerError.sourceConflict);
            }
            target = await _entry(match.id);
            if (target.bookId != preview.bookId ||
                target.version != match.version) {
              throw const LedgerException(LedgerError.staleVersion);
            }
          }
          final token = known && target == null ? item.rowKey : item.sourceKey;
          final previous = target == null
              ? await _findImportSource(preview.bookId, item.sourceType, token)
              : null;
          if (previous != null) return (entry: previous, result: 0);
          final catalog = await catalogForBook(preview.bookId);
          final draft = await _importDraft(
            catalog,
            candidate,
            target,
            resolved,
            createMissing: createMissing,
          );
          final memo = item.memoSpecified
              ? (item.memo.isEmpty ? null : item.memo)
              : target?.memo;
          LedgerTransaction saved;
          var result = 1;
          if (target == null) {
            if (item.reimbursement == 'receipt' && draft is Refund) {
              await markReimbursement(await _entry(draft.originalId));
            }
            saved = await post(
              bookId: preview.bookId,
              draft: draft,
              occurredAt: item.date,
              memo: memo,
              source: (type: item.sourceType, key: token),
            );
          } else {
            final originalVersion = target.version;
            if (target.deletedAt != null) {
              target = await restore(
                target.id,
                expectedVersion: target.version,
              );
            }
            saved = await replace(
              id: target.id,
              expectedVersion: target.version,
              draft: draft,
              occurredAt: item.date,
              memo: memo,
            );
            result = saved.version == originalVersion ? 0 : 2;
          }
          if (item.reimbursement == 'claim') {
            await markReimbursement(saved);
            final marked = await _entry(saved.id);
            if (result == 0 && marked.version != saved.version) result = 2;
            saved = marked;
          }
          if (item.tags case final names?) {
            final available = await tags(preview.bookId);
            final selected = <String>{};
            for (final name in names.toSet()) {
              final tag = available
                  .where((tag) => tag.name == name)
                  .singleOrNull;
              if (tag != null) {
                selected.add(tag.id);
              } else if (createMissing) {
                selected.add((await saveTag(preview.bookId, name)).id);
              } else {
                throw const LedgerException(LedgerError.invalidManagement);
              }
            }
            final tagged = await setEntryTags((
              id: saved.id,
              version: saved.version,
            ), selected);
            if (result == 0 && tagged.version != saved.version) result = 2;
            saved = tagged;
          }
          return (entry: saved, result: result);
        });
        if (outcome.entry case final entry?) {
          if (item.exportedId case final id?) resolved[id] = entry.id;
        }
        switch (outcome.result) {
          case 0:
            duplicates++;
          case 1:
            imported++;
          case 2:
            overwritten++;
        }
      } on LedgerException catch (error) {
        failures[item.row] = error.code;
      }
      progress?.call(index + 1, ordered.length);
    }
    if (canceled?.call() == true) throw const ImportCanceled();
    return (
      imported: imported,
      overwritten: overwritten,
      duplicates: duplicates,
      failures: failures,
    );
  });

  Future<LedgerTransaction?> _findImportSource(
    String book,
    String type,
    String key,
  ) async {
    final row = await _db.one(
      'SELECT transaction_id FROM transaction_sources WHERE book_id = ? AND source_type = ? AND source_key = ?',
      [book, type, key],
    );
    return row == null ? null : _entry(row.read<String>('transaction_id'));
  }

  Future<LedgerDraft> _importDraft(
    LedgerCatalog catalog,
    ImportCandidate candidate,
    LedgerTransaction? target,
    Map<String, String> resolved, {
    required bool createMissing,
  }) async {
    final item = candidate.line;
    final book = catalog.book;
    final group = item.kind == TransactionKind.income
        ? CategoryKind.income
        : CategoryKind.expense;
    final wallets = {...catalog.walletProfiles};
    final createdWallets = <Account>[];
    final categories = {...catalog.categoryProfiles};
    Never missing() =>
        throw const LedgerException(LedgerError.invalidManagement);
    Future<Account> wallet(
      String? name,
      String fallback,
      Currency currency,
      AccountKind kind,
    ) async {
      final staged = createdWallets
          .where((wallet) => wallet.name == name && wallet.currency == currency)
          .firstOrNull;
      if (staged != null) return staged;
      if (name == null) {
        final current = wallets[fallback];
        if (current == null ||
            current.archived ||
            current.account.currency != currency) {
          missing();
        }
        return current.account;
      }
      final found = wallets.values
          .where(
            (profile) =>
                profile.account.name == name &&
                profile.account.currency == currency,
          )
          .toList();
      if (found.length == 1 &&
          (!found.single.archived ||
              target?.plan.postings.any(
                    (p) => p.accountId == found.single.account.id,
                  ) ==
                  true)) {
        return found.single.account;
      }
      if (found.isNotEmpty || !createMissing) missing();
      final created = await createAccount(
        bookId: book.id,
        name: name,
        currency: currency,
        kind: kind,
      );
      createdWallets.add(created);
      return created;
    }

    Future<String> category(String name, [String? parentName]) async {
      final parent = parentName == null ? null : await category(parentName);
      final found = categories.values
          .where(
            (profile) =>
                profile.category.kind == group &&
                profile.category.name == name &&
                profile.parentId == parent,
          )
          .toList();
      if (found.length == 1 &&
          ((!found.single.archived && !found.single.hidden) ||
              target?.plan.allocations.any(
                    (split) => split.categoryId == found.single.category.id,
                  ) ==
                  true)) {
        return found.single.category.id;
      }
      if (found.isNotEmpty || !createMissing) missing();
      final saved = await saveCategory(
        bookId: book.id,
        name: name,
        kind: group,
        parentId: parent,
        position: categories.length,
        hidden: false,
        archived: false,
        decoration: (
          symbol: group == CategoryKind.income
              ? LedgerSymbol.income
              : LedgerSymbol.shopping,
          tint: LedgerTint.gray,
        ),
      );
      categories[saved.category.id] = saved;
      return saved.category.id;
    }

    final original = item.originalId ?? target?.plan.originalId;
    if (item.kind == TransactionKind.refund && original == null) {
      throw const LedgerException(LedgerError.invalidRefund);
    }
    if (item.kind == TransactionKind.refund) {
      final originalId = resolved[original] ?? original!;
      final prior = await find(originalId);
      final origin = prior?.plan.postings.first;
      final isReimbursement = item.reimbursement == 'receipt';
      if (prior == null ||
          prior.bookId != book.id ||
          origin!.currency != item.money.currency ||
          (!isReimbursement &&
              item.account != null &&
              wallets[origin.accountId]?.account.name != item.account)) {
        throw const LedgerException(LedgerError.invalidRefund);
      }
      final allocations = [
        for (final split in item.splits)
          (
            categoryId: await category(split.category, split.parent),
            minor: split.minor,
          ),
      ];
      if (allocations.isEmpty) {
        final named = item.subcategory ?? item.category;
        final matches = prior.plan.allocations.where(
          (allocation) =>
              named == null ||
              catalog.categories[allocation.categoryId]?.name == named,
        );
        final selected = matches.singleOrNull;
        if (selected == null) {
          throw const LedgerException(LedgerError.invalidSplits);
        }
        allocations.add((
          categoryId: selected.categoryId,
          minor: item.money.minor,
        ));
      }
      return Refund(
        originalId,
        allocations,
        receivingAccountId: isReimbursement
            ? (await wallet(
                item.account,
                candidate.account,
                item.money.currency,
                item.accountKind,
              )).id
            : null,
      );
    }
    final account = await wallet(
      item.account,
      target?.plan.postings.first.accountId ?? candidate.account,
      item.money.currency,
      item.accountKind,
    );
    final amount = AccountAmount(account.id, item.money, rate: item.rate);
    switch (item.kind) {
      case TransactionKind.transfer:
        if (item.destination == null) missing();
        final prior = target?.plan.kind == TransactionKind.transfer
            ? target!.plan.postings[1]
            : null;
        final historic =
            item.destinationAmount == null &&
                item.exportedId != null &&
                prior?.accountId != null &&
                wallets[prior!.accountId]?.account.name == item.destination
            ? prior
            : null;
        if (item.exportedId != null &&
            item.destinationAmount == null &&
            historic == null &&
            !wallets.values.any(
              (wallet) =>
                  wallet.account.name == item.destination &&
                  wallet.account.currency == item.money.currency,
            )) {
          throw const LedgerException(LedgerError.invalidTransfer);
        }
        final to =
            item.destinationAmount ??
            (historic == null
                ? item.money
                : Money(historic.currency, historic.minor.abs()));
        final destination = await wallet(
          item.destination,
          '',
          to.currency,
          item.destinationKind,
        );
        return Transfer(
          from: amount,
          to: AccountAmount(
            destination.id,
            to,
            rate: item.destinationRate ?? historic?.rate,
          ),
        );
      case TransactionKind.opening:
        return BalanceEntry.opening(amount);
      case TransactionKind.adjustment:
        return BalanceEntry.adjustment(amount);
      case TransactionKind.refund:
        throw const LedgerException(LedgerError.invalidRefund);
      case TransactionKind.expense:
      case TransactionKind.income:
        final List<Allocation> allocations;
        if (item.splits.isNotEmpty) {
          allocations = [
            for (final split in item.splits)
              (
                categoryId: await category(split.category, split.parent),
                minor: split.minor,
              ),
          ];
        } else if (item.category == null &&
            item.subcategory == null &&
            target != null) {
          final original = target.plan.allocations;
          if (original.length != 1 &&
              item.money.minor != target.plan.postings.first.minor.abs()) {
            throw const LedgerException(LedgerError.invalidSplits);
          }
          allocations = [
            for (final split in original)
              (
                categoryId: split.categoryId,
                minor: original.length == 1 ? item.money.minor : split.minor,
              ),
          ];
        } else {
          final name = item.subcategory ?? item.category;
          final id = name == null
              ? candidate.category
              : await category(
                  name,
                  item.subcategory == null ? null : item.category,
                );
          if (id.isEmpty) missing();
          allocations = [(categoryId: id, minor: item.money.minor)];
        }
        return item.kind == TransactionKind.income
            ? CashFlow.income(amount, allocations)
            : CashFlow.expense(amount, allocations);
    }
  }

  Future<List<List<String>>> csvExportRows(
    String bookId, {
    DateTime? from,
    DateTime? until,
    String? account,
    String? category,
    TransactionKind? kind,
  }) => _db.transaction(() async {
    final book = await _book(bookId);
    final rows = await _db.rows(
      '''
      SELECT t.id, t.kind, t.occurred_at, t.memo, t.original_id, e.minor, e.currency_code, c.scale,
        CASE WHEN EXISTS (SELECT 1 FROM reimbursement_claims r WHERE r.transaction_id = t.id) THEN 'claim'
          WHEN EXISTS (SELECT 1 FROM transaction_sources r WHERE r.transaction_id = t.id AND r.source_type = 'reimbursement') THEN 'receipt'
        END AS reimbursement,
        a.name AS account, a.kind AS account_kind, e.rate_numerator, e.rate_denominator,
        other.name AS to_account, other.kind AS to_kind, q.minor AS to_minor, q.currency_code AS to_currency,
        tc.scale AS to_scale, q.rate_numerator AS to_rate_numerator, q.rate_denominator AS to_rate_denominator,
        (SELECT k.name FROM transaction_splits s JOIN categories k ON k.id = s.category_id
          WHERE s.transaction_id = t.id ORDER BY s.category_id LIMIT 1) AS category,
        (SELECT COUNT(*) FROM transaction_splits s WHERE s.transaction_id = t.id) AS split_count,
        (SELECT json_group_array(json_object('category', k.name, 'parent', parent.name, 'minor', CAST(s.minor AS TEXT)))
          FROM transaction_splits s JOIN categories k ON s.category_id = k.id
          LEFT JOIN categories parent ON parent.id = k.parent_id
          WHERE s.transaction_id = t.id) AS allocations,
        (SELECT json_group_array(g.name) FROM transaction_tags x JOIN tags g ON g.id = x.tag_id
          WHERE x.transaction_id = t.id) AS tags
      FROM transactions t JOIN transaction_entries e ON e.transaction_id = t.id AND e.ordinal = 0
      JOIN currencies c ON e.currency_code = c.code
      LEFT JOIN accounts a ON e.account_id = a.id
      LEFT JOIN transaction_entries q ON t.kind = 'transfer' AND q.transaction_id = t.id AND q.ordinal = 1
      LEFT JOIN accounts other ON other.id = q.account_id
      LEFT JOIN currencies tc ON tc.code = q.currency_code
      WHERE t.book_id = ? AND t.deleted_at IS NULL
        ${from == null ? '' : 'AND t.occurred_at >= ?'}
        ${until == null ? '' : 'AND t.occurred_at < ?'}
        ${kind == null ? '' : 'AND t.kind = ?'}
        ${account == null ? '' : 'AND (e.account_id = ? OR q.account_id = ?)'}
        ${category == null ? '' : 'AND EXISTS (SELECT 1 FROM transaction_splits f WHERE f.transaction_id = t.id AND f.category_id = ?)'}
      ORDER BY t.occurred_at, t.id
    ''',
      [
        bookId,
        if (from != null) from.millisecondsSinceEpoch,
        if (until != null) until.millisecondsSinceEpoch,
        if (kind != null) kind.name,
        if (account != null) ...[account, account],
        ?category,
      ],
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
        'book',
        'book_currency',
        'original_id',
        'tags_json',
        'currency_scale',
        'account_kind',
        'rate_numerator',
        'rate_denominator',
        'to_kind',
        'to_amount',
        'to_currency',
        'to_scale',
        'to_rate_numerator',
        'to_rate_denominator',
        'memo_json',
        'reimbursement',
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
            Currency(row.read<String>('currency_code'), row.read<int>('scale')),
            _exportMinor(row),
          ).toDecimal(),
          row.read<String>('currency_code'),
          spreadsheetCell(row.readNullable<String>('account') ?? ''),
          spreadsheetCell(row.readNullable<String>('to_account') ?? ''),
          spreadsheetCell(row.readNullable<String>('category') ?? ''),
          row.read<int>('split_count').toString(),
          row.read<String>('allocations'),
          spreadsheetCell(row.readNullable<String>('memo') ?? ''),
          spreadsheetCell(book.name),
          book.currency.code,
          row.readNullable<String>('original_id') ?? '',
          row.read<String>('tags'),
          row.read<int>('scale').toString(),
          for (final field in [
            'account_kind',
            'rate_numerator',
            'rate_denominator',
            'to_kind',
          ])
            row.readNullable<String>(field) ?? '',
          if (row.readNullable<String>('to_currency') case final code?)
            Money(
              Currency(code, row.read<int>('to_scale')),
              row.read<int>('to_minor').abs(),
            ).toDecimal()
          else
            '',
          row.readNullable<String>('to_currency') ?? '',
          row.readNullable<int>('to_scale')?.toString() ?? '',
          row.readNullable<String>('to_rate_numerator') ?? '',
          row.readNullable<String>('to_rate_denominator') ?? '',
          jsonEncode(row.readNullable<String>('memo')),
          row.readNullable<String>('reimbursement') ?? '',
        ],
    ];
  });

  int _exportMinor(QueryRow row) {
    final minor = row.read<int>('minor');
    if (const ['opening', 'adjustment'].contains(row.read<String>('kind'))) {
      return row.readNullable<String>('account_kind') == 'liability'
          ? -minor
          : minor;
    }
    return minor.abs();
  }
}
