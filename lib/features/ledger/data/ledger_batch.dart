part of 'drift_ledger_repository.dart';

extension LedgerBatch on DriftLedgerRepository {
  Future<void> batchRemove(Iterable<EntrySelection> selections) =>
      _db.transaction(() async {
        final entries = await _resolveSelections(selections);
        entries.sort(
          (left, right) => (left.plan.kind == TransactionKind.refund ? 0 : 1)
              .compareTo(right.plan.kind == TransactionKind.refund ? 0 : 1),
        );
        for (final entry in entries) {
          await delete(entry.id, expectedVersion: entry.version);
        }
      });

  Future<void> batchEdit(
    Iterable<EntrySelection> selections, {
    String? categoryId,
    String? accountId,
    String? memo,
    DateTime? occurredAt,
  }) => _db.transaction(() async {
    final entries = await _resolveSelections(selections);
    final requested = accountId == null ? null : await wallet(accountId);
    if (requested?.archived == true) {
      throw const LedgerException(LedgerError.invalidManagement);
    }
    for (final entry in entries) {
      final book = await _book(entry.bookId);
      final date = occurredAt ?? entry.occurredAt;
      final note = memo == null
          ? entry.memo
          : memo.trim().isEmpty
          ? null
          : memo.trim();
      if (categoryId == null && accountId == null) {
        await _mutate(
          entry,
          book,
          plan: entry.plan,
          occurredAt: date,
          memo: note,
          deletedAt: null,
          rewriteEntries: false,
        );
      } else {
        final first = entry.plan.postings.first;
        if (requested != null &&
            (requested.account.bookId != book.id ||
                requested.account.currency != first.currency)) {
          throw const LedgerException(LedgerError.invalidManagement);
        }
        final categories = await categoryProfiles(book.id);
        if (categoryId != null &&
            (entry.plan.allocations.length != 1 ||
                !categories.any(
                  (category) =>
                      category.category.id == categoryId &&
                      !category.archived &&
                      !category.hidden,
                ))) {
          throw const LedgerException(LedgerError.invalidManagement);
        }
        final draft = _draftFromEntry(
          entry,
          (posting) => posting == first && requested != null
              ? requested.account.id
              : posting.accountId!,
          (allocation) => categoryId ?? allocation.categoryId,
        );
        await replace(
          id: entry.id,
          expectedVersion: entry.version,
          draft: draft,
          occurredAt: date,
          memo: note,
        );
      }
    }
  });

  /// Uses equivalent receiving accounts and a new linked identity in the target book.
  Future<void> moveEntries(
    Iterable<EntrySelection> selections,
    String destination,
  ) => _db.transaction(() async {
    final entries = await _resolveSelections(selections);
    final target = await _book(destination);
    final targetWallets = (await wallets(destination))
        .where((wallet) => !wallet.archived)
        .toList();
    final targetCategories = (await categoryProfiles(destination))
        .where((item) => !item.archived)
        .toList();
    final targetTags = {
      for (final tag in await tags(destination)) tag.name: tag,
    };
    for (final entry in entries) {
      final source = await _book(entry.bookId);
      if (source.id == target.id || source.currency != target.currency) {
        throw const LedgerException(LedgerError.incompatibleMove);
      }
      if (await _db.one(
            'SELECT id FROM transactions WHERE original_id = ? LIMIT 1',
            [entry.id],
          ) !=
          null) {
        throw const LedgerException(LedgerError.linkedTransaction);
      }
      if (_db.schemaVersion >= 6 &&
          await _db.one(
                '''
        SELECT 1 AS linked WHERE EXISTS (SELECT 1 FROM attachments WHERE transaction_id = ?)
          OR EXISTS (SELECT 1 FROM reimbursement_claims WHERE transaction_id = ?)
      ''',
                [entry.id, entry.id],
              ) !=
              null) {
        throw const LedgerException(LedgerError.linkedTransaction);
      }
      final sourceWallets = {
        for (final wallet in await wallets(source.id))
          wallet.account.id: wallet,
      };
      final sourceCategories = {
        for (final category in await categoryProfiles(source.id))
          category.category.id: category,
      };
      final accountMap = <String, String>{};
      for (final posting in entry.plan.postings.where(
        (item) => item.accountId != null,
      )) {
        final wallet = sourceWallets[posting.accountId]!.account;
        final matches = targetWallets.where(
          (item) =>
              (item.account.name, item.account.currency, item.account.kind) ==
              (wallet.name, wallet.currency, wallet.kind),
        );
        if (matches.length != 1) {
          throw const LedgerException(LedgerError.incompatibleMove);
        }
        accountMap[wallet.id] = matches.single.account.id;
      }
      final categoryMap = <String, String>{};
      Future<String> mapCategory(CategoryProfile original) async {
        final profile = sourceCategories[original.mergedId] ?? original;
        final category = profile.category;
        if (categoryMap[category.id] case final mapped?) return mapped;
        final parent = sourceCategories[profile.parentId];
        final parentId = parent == null ? null : await mapCategory(parent);
        final candidates = targetCategories.where(
          (item) =>
              item.parentId == parentId &&
              item.category.name == category.name &&
              item.category.kind == category.kind,
        );
        if (candidates.length > 1) {
          throw const LedgerException(LedgerError.incompatibleMove);
        }
        final destination =
            candidates.singleOrNull ??
            await saveCategory(
              bookId: target.id,
              name: category.name,
              kind: category.kind,
              parentId: parentId,
              position: profile.position,
              hidden: false,
              archived: false,
              decoration: profile.decoration,
            );
        if (candidates.isEmpty) targetCategories.add(destination);
        return categoryMap[category.id] = destination.category.id;
      }

      for (final allocation in entry.plan.allocations) {
        final profile = sourceCategories[allocation.categoryId]!;
        categoryMap[allocation.categoryId] = await mapCategory(profile);
      }
      final draft = _draftFromEntry(
        entry,
        (posting) => accountMap[posting.accountId]!,
        (allocation) => categoryMap[allocation.categoryId]!,
      );
      final moved = await post(
        bookId: target.id,
        draft: draft,
        occurredAt: entry.occurredAt,
        memo: entry.memo,
        source: (type: 'book-move', key: entry.id),
      );
      final transferredTags = <String>{};
      for (final prior in await tagsForEntry(entry.id)) {
        final tag = targetTags[prior.name];
        if (tag?.archived == true) {
          throw const LedgerException(LedgerError.incompatibleMove);
        }
        final mapped = tag ?? await saveTag(target.id, prior.name);
        targetTags[prior.name] = mapped;
        transferredTags.add(mapped.id);
      }
      if (transferredTags.isNotEmpty) {
        await setEntryTags((
          id: moved.id,
          version: moved.version,
        ), transferredTags);
      }
      await delete(entry.id, expectedVersion: entry.version);
    }
  });

  Future<bool> movedFrom(String id) async =>
      await _db.one(
        "SELECT transaction_id FROM transaction_sources WHERE source_type = 'book-move' AND source_key = ? LIMIT 1",
        [id],
      ) !=
      null;

  Future<List<LedgerTransaction>> _resolveSelections(
    Iterable<EntrySelection> selections,
  ) async {
    final unique = selections.toSet();
    if (unique.isEmpty ||
        unique.length > 200 ||
        unique.map((item) => item.id).toSet().length != unique.length) {
      throw const LedgerException(LedgerError.invalidManagement);
    }
    return [
      for (final selection in unique)
        await _expected(selection.id, selection.version, deleted: false),
    ];
  }

  static LedgerDraft _draftFromEntry(
    LedgerTransaction entry,
    String Function(Posting) accountFor,
    String Function(ValuedAllocation) categoryFor,
  ) {
    AccountAmount amount(Posting row) => AccountAmount(
      accountFor(row),
      Money(row.currency, row.minor.abs()),
      rate: row.rate,
    );
    final first = entry.plan.postings.first;
    switch (entry.plan.kind) {
      case TransactionKind.income:
      case TransactionKind.expense:
        final groups = <String, BigInt>{};
        for (final split in entry.plan.allocations) {
          groups.update(
            categoryFor(split),
            (value) => value + BigInt.from(split.minor),
            ifAbsent: () => BigInt.from(split.minor),
          );
        }
        final allocations = [
          for (final row in groups.entries)
            (categoryId: row.key, minor: checkedMinor(row.value)),
        ];
        return entry.plan.kind == TransactionKind.expense
            ? CashFlow.expense(amount(first), allocations)
            : CashFlow.income(amount(first), allocations);
      case TransactionKind.transfer:
        return Transfer(
          from: amount(first),
          to: amount(entry.plan.postings[1]),
        );
      case TransactionKind.refund:
      case TransactionKind.opening:
      case TransactionKind.adjustment:
        throw const LedgerException(LedgerError.linkedTransaction);
    }
  }
}
