part of 'drift_ledger_repository.dart';

extension LedgerReimbursements on DriftLedgerRepository {
  Future<void> markReimbursement(
    LedgerTransaction bill,
  ) => _db.transaction(() async {
    final original = await _expected(bill.id, bill.version, deleted: false);
    if (original.plan.kind != TransactionKind.expense) {
      throw const LedgerException(LedgerError.invalidRefund);
    }
    final inserted = await _db.customUpdate(
      'INSERT OR IGNORE INTO reimbursement_claims (transaction_id) VALUES (?)',
      variables: [Variable(bill.id)],
    );
    if (inserted != 0) await _publishReimbursement(original);
  });

  Future<void> removeReimbursement(String id) => _db.transaction(() async {
    if (await _db.one(
          '''
          SELECT t.id FROM transactions t JOIN transaction_sources s ON s.transaction_id = t.id
          WHERE t.original_id = ? AND s.source_type = 'reimbursement' LIMIT 1
        ''',
          [id],
        ) !=
        null) {
      throw const LedgerException(LedgerError.linkedTransaction);
    }
    await _db.customStatement(
      'DELETE FROM reimbursement_claims WHERE transaction_id = ?',
      [id],
    );
    await _publishReimbursement(await _entry(id));
  });

  Future<void> _publishReimbursement(LedgerTransaction original) async {
    await _mutate(
      original,
      await _book(original.bookId),
      plan: original.plan,
      occurredAt: original.occurredAt,
      memo: original.memo,
      deletedAt: original.deletedAt,
      rewriteEntries: false,
    );
  }

  Future<List<Reimbursement>> reimbursements(String bookId) => _db.transaction(
    () async {
      final rows = await _db.rows(
        '''
          SELECT t.id FROM reimbursement_claims c JOIN transactions t ON t.id = c.transaction_id
          WHERE t.book_id = ? AND t.deleted_at IS NULL ORDER BY t.occurred_at DESC, t.id
        ''',
        [bookId],
      );
      return [
        for (final row in rows) (await reimbursement(row.read<String>('id')))!,
      ];
    },
  );

  Future<Reimbursement?> reimbursement(String id) => _db.transaction(() async {
    if (await _db.one(
          'SELECT transaction_id FROM reimbursement_claims WHERE transaction_id = ?',
          [id],
        ) ==
        null) {
      return null;
    }
    final bill = await _entry(id);
    final remaining = bill.deletedAt == null
        ? await refundCapacity(id)
        : const <String, int>{};
    final rows = await _db.rows(
      '''
      SELECT t.id FROM transactions t JOIN transaction_sources s ON s.transaction_id = t.id
      WHERE t.original_id = ? AND t.deleted_at IS NULL AND s.source_type = 'reimbursement'
      ORDER BY t.occurred_at DESC, t.id
    ''',
      [id],
    );
    final receipts = [
      for (final row in rows) await _entry(row.read<String>('id')),
    ];
    return (
      bill: bill,
      remainingMinor: remaining.values.fold(0, (sum, value) => sum + value),
      paidMinor: receipts.fold(
        0,
        (sum, receipt) => sum + receipt.plan.postings.first.minor,
      ),
      receipts: receipts,
    );
  });

  Future<LedgerTransaction> recordReimbursement({
    required String id,
    required String attempt,
    required String receivingAccount,
    required int minor,
    required DateTime occurredAt,
  }) => _db.transaction(() async {
    final original = await _entry(id);
    final key = '$id/$attempt';
    final prior = await _db.one(
      '''
      SELECT transaction_id FROM transaction_sources
      WHERE book_id = ? AND source_type = 'reimbursement' AND source_key = ?
    ''',
      [original.bookId, key],
    );
    if (prior != null) {
      final receipt = await _entry(prior.read<String>('transaction_id'));
      final posting = receipt.plan.postings.first;
      if (posting.minor != minor ||
          posting.accountId != receivingAccount ||
          receipt.occurredAt.millisecondsSinceEpoch !=
              occurredAt.millisecondsSinceEpoch) {
        throw const LedgerException(LedgerError.sourceConflict);
      }
      return receipt;
    }
    if (occurredAt.isBefore(original.occurredAt) ||
        original.deletedAt != null ||
        minor <= 0 ||
        await reimbursement(id) == null) {
      throw const LedgerException(LedgerError.invalidRefund);
    }
    final walletProfile = await wallet(receivingAccount);
    if (walletProfile.archived) {
      throw const LedgerException(LedgerError.invalidRefund);
    }
    final available = await refundCapacity(id);
    var rest = minor;
    final splits = <Allocation>[];
    for (final item in available.entries) {
      final assigned = rest < item.value ? rest : item.value;
      if (assigned > 0) splits.add((categoryId: item.key, minor: assigned));
      rest -= assigned;
      if (rest == 0) break;
    }
    if (rest != 0) throw const LedgerException(LedgerError.refundLimit);
    return post(
      bookId: original.bookId,
      draft: Refund(id, splits, receivingAccountId: receivingAccount),
      occurredAt: occurredAt,
      source: (type: 'reimbursement', key: key),
    );
  });
}
