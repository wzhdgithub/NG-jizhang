import 'dart:convert';
import 'dart:typed_data';

import 'package:accounting/core/database/ledger_database.dart';
import 'package:accounting/features/auto_entry/data/capture_inbox.dart';
import 'package:accounting/features/auto_entry/domain/capture_candidate.dart';
import 'package:accounting/core/money/money.dart';
import 'package:accounting/features/import_export/domain/import_sheet.dart';
import 'package:accounting/features/ledger/data/ledger_outbox.dart';
import 'package:accounting/features/ledger/data/ledger_store.dart';
import 'package:accounting/features/ledger/domain/ledger.dart';
import 'package:accounting/features/ledger/domain/ledger_extensions.dart';
import 'package:accounting/features/ledger/domain/ledger_management.dart';
import 'package:accounting/features/ledger/domain/insight_models.dart';
import 'package:drift/drift.dart' show QueryRow, Variable;
import 'package:accounting/features/ledger/domain/posting_rules.dart';
import 'package:uuid/uuid.dart';

part 'ledger_workspace.dart';
part 'ledger_management_store.dart';
part 'ledger_activity_query.dart';
part 'ledger_batch.dart';
part 'ledger_reports.dart';
part 'ledger_widget_stats.dart';
part 'ledger_budgets.dart';
part 'ledger_presets.dart';
part 'ledger_reimbursements.dart';
part 'ledger_attachments.dart';
part 'ledger_exchange.dart';

typedef TransactionCursor = ({DateTime occurredAt, String id});
typedef TransactionSummary = ({
  TransactionCursor cursor,
  String version,
  TransactionKind kind,
  String? memo,
  String? accountId,
  String? categoryId,
  Money? amount,
});

final class DriftLedgerRepository {
  DriftLedgerRepository(this._db, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now,
      _store = LedgerStore(_db),
      outbox = LedgerOutbox(_db);

  final LedgerDatabase _db;
  final LedgerStore _store;
  final DateTime Function() _clock;
  final LedgerOutbox outbox;
  static const _uuid = Uuid();

  Future<Book> createBook(String name, Currency currency) =>
      _db.transaction(() async {
        await _registerCurrency(currency);
        final book = (
          id: _uuid.v4(),
          name: _requiredText(name),
          currency: currency,
        );
        await _db.customStatement(
          'INSERT INTO books (id, name, currency_code) VALUES (?, ?, ?)',
          [book.id, book.name, currency.code],
        );
        return book;
      });

  Future<Account> createAccount({
    required String bookId,
    required String name,
    required Currency currency,
    required AccountKind kind,
  }) => _db.transaction(() async {
    await _book(bookId);
    await _registerCurrency(currency);
    final account = (
      id: _uuid.v4(),
      bookId: bookId,
      name: _requiredText(name),
      currency: currency,
      kind: kind,
    );
    final hasProfile = _db.schemaVersion >= 4;
    await _db.customStatement(
      'INSERT INTO accounts (id, book_id, name, currency_code, kind${hasProfile ? ', wallet_type' : ''}) '
      'VALUES (?, ?, ?, ?, ?${hasProfile ? ', ?' : ''})',
      [
        account.id,
        bookId,
        account.name,
        currency.code,
        kind.name,
        if (hasProfile)
          (kind == AccountKind.asset
                  ? WalletType.custom
                  : WalletType.customLiability)
              .name,
      ],
    );
    return account;
  });

  Future<Category> createCategory({
    required String bookId,
    required String name,
    required CategoryKind kind,
  }) => _db.transaction(() async {
    await _book(bookId);
    final category = (
      id: _uuid.v4(),
      bookId: bookId,
      name: _requiredText(name),
      kind: kind,
    );
    final hasProfile = _db.schemaVersion >= 4;
    await _db.customStatement(
      'INSERT INTO categories (id, book_id, name, kind${hasProfile ? ', symbol' : ''}) '
      'VALUES (?, ?, ?, ?${hasProfile ? ', ?' : ''})',
      [
        category.id,
        bookId,
        category.name,
        kind.name,
        if (hasProfile)
          (kind == CategoryKind.income
                  ? LedgerSymbol.income
                  : LedgerSymbol.shopping)
              .name,
      ],
    );
    return category;
  });

  Future<LedgerTransaction> post({
    required String bookId,
    required LedgerDraft draft,
    required DateTime occurredAt,
    String? memo,
    SourceReference? source,
  }) => _db.transaction(() async {
    final book = await _book(bookId);
    if (draft is Refund &&
        draft.receivingAccountId != null &&
        source?.type != 'reimbursement') {
      throw const LedgerException(LedgerError.invalidRefund);
    }
    String? intent;
    if (source != null) {
      _requiredText(source.type);
      _requiredText(source.key);
      intent = _sourceIntent(draft, occurredAt, memo);
      final previous = await _db.one(
        '''
        SELECT transaction_id, intent FROM transaction_sources
        WHERE book_id = ? AND source_type = ? AND source_key = ?
        ''',
        [bookId, source.type, source.key],
      );
      if (previous != null) {
        if (previous.read<String>('intent') != intent) {
          throw const LedgerException(LedgerError.sourceConflict);
        }
        return _entry(previous.read<String>('transaction_id'));
      }
    }

    final id = _uuid.v4();
    final plan = await _plan(book, draft, id, occurredAt: occurredAt);
    final entry = (
      id: id,
      bookId: bookId,
      version: _uuid.v4(),
      occurredAt: _normalize(occurredAt),
      memo: memo,
      plan: plan,
      source: source,
      deletedAt: null as DateTime?,
    );
    await _db.customStatement(
      '''
      INSERT INTO transactions (id, book_id, version_id, kind, occurred_at, memo, original_id)
      VALUES (?, ?, ?, ?, ?, ?, ?)
      ''',
      [
        id,
        bookId,
        entry.version,
        plan.kind.name,
        occurredAt.millisecondsSinceEpoch,
        memo,
        plan.originalId,
      ],
    );
    if (source != null) {
      await _db.customStatement(
        '''
        INSERT INTO transaction_sources (book_id, source_type, source_key, transaction_id, intent)
        VALUES (?, ?, ?, ?, ?)
        ''',
        [bookId, source.type, source.key, id, intent],
      );
    }
    await _store.writeEntries(entry);
    await outbox.enqueue(
      entry: entry,
      book: book,
      previousVersion: null,
      changedAt: _clock(),
    );
    return entry;
  });

  Future<LedgerTransaction> replace({
    required String id,
    required String expectedVersion,
    required LedgerDraft draft,
    required DateTime occurredAt,
    String? memo,
  }) => _db.transaction(() async {
    final current = await _expected(id, expectedVersion, deleted: false);
    if (current.source?.type == 'reimbursement') {
      throw const LedgerException(LedgerError.linkedTransaction);
    }
    if (current.plan.kind != draft.kind) {
      throw const LedgerException(LedgerError.transactionKindChange);
    }
    if (draft is Refund &&
        (draft.originalId != current.plan.originalId ||
            draft.receivingAccountId != null)) {
      throw const LedgerException(LedgerError.invalidRefund);
    }
    final book = await _book(current.bookId);
    var plan = await _plan(
      book,
      draft,
      id,
      occurredAt: _normalize(occurredAt) == current.occurredAt
          ? null
          : occurredAt,
    );
    if (draft is Refund &&
        current.plan.allocations.length == plan.allocations.length &&
        plan.allocations.every(
          (split) => current.plan.allocations.any(
            (saved) =>
                saved.categoryId == split.categoryId &&
                saved.minor == split.minor,
          ),
        )) {
      // A memo or date edit must retain the refund's historical rounding.
      plan = current.plan;
    }
    final unchangedPlan =
        current.plan.postings.length == plan.postings.length &&
        current.plan.postings.indexed.every(
          (item) => item.$2 == plan.postings[item.$1],
        ) &&
        current.plan.allocations.length == plan.allocations.length &&
        current.plan.allocations.toSet().containsAll(plan.allocations);
    if (unchangedPlan && current.occurredAt == _normalize(occurredAt)) {
      if (current.memo == memo) return current;
      return _mutate(
        current,
        book,
        plan: current.plan,
        occurredAt: occurredAt,
        memo: memo,
        deletedAt: null,
        rewriteEntries: false,
      );
    }
    await _checkNoActiveRefund(current);
    return _mutate(
      current,
      book,
      plan: plan,
      occurredAt: occurredAt,
      memo: memo,
      deletedAt: null,
      rewriteEntries: true,
    );
  });

  Future<LedgerTransaction> delete(
    String id, {
    required String expectedVersion,
  }) => _db.transaction(() async {
    final current = await _expected(id, expectedVersion, deleted: false);
    await _checkNoActiveRefund(current);
    return _mutate(
      current,
      await _book(current.bookId),
      plan: current.plan,
      occurredAt: current.occurredAt,
      memo: current.memo,
      deletedAt: _clock(),
      rewriteEntries: false,
    );
  });

  Future<LedgerTransaction> restore(
    String id, {
    required String expectedVersion,
  }) => _db.transaction(() async {
    final current = await _expected(id, expectedVersion, deleted: true);
    if (_db.schemaVersion >= 4 && await movedFrom(current.id)) {
      throw const LedgerException(LedgerError.linkedTransaction);
    }
    final book = await _book(current.bookId);
    PostingPlan? refundPlan;
    if (current.plan.originalId case final originalId?) {
      refundPlan = await _plan(
        book,
        Refund(
          originalId,
          current.plan.allocations.map(
            (split) => (categoryId: split.categoryId, minor: split.minor),
          ),
          receivingAccountId: current.source?.type == 'reimbursement'
              ? current.plan.postings.first.accountId
              : null,
        ),
        current.id,
        occurredAt: current.occurredAt,
      );
    }
    if (refundPlan != null) {
      final saved = current.plan.postings.first;
      final target = refundPlan.postings.first;
      if ((saved.accountId, saved.currency, saved.rate) !=
          (target.accountId, target.currency, target.rate)) {
        throw const LedgerException(LedgerError.invalidRefund);
      }
    }
    if (current.plan.kind == TransactionKind.opening) {
      await _checkOpening(current.plan.postings.first.accountId!, current.id);
    }
    return _mutate(
      current,
      book,
      plan: refundPlan ?? current.plan,
      occurredAt: current.occurredAt,
      memo: current.memo,
      deletedAt: null,
      rewriteEntries: refundPlan != null,
    );
  });

  Future<LedgerTransaction?> find(String id) =>
      _db.transaction(() => _store.read(id));

  Future<AccountBalance> balance(String accountId) async {
    final account = await _store.account(accountId);
    if (account == null) {
      throw const LedgerException(LedgerError.unknownAccount);
    }
    return _store.balance(account);
  }

  Future<BookTotals> totals(
    String bookId, {
    DateTime? start,
    DateTime? end,
  }) async {
    await _book(bookId);
    if (start != null && end != null && !start.isBefore(end)) {
      throw ArgumentError('Expected an increasing date range');
    }
    return _store.totals(bookId, start: start, end: end);
  }

  Future<List<TransactionSummary>> list(
    String bookId, {
    TransactionCursor? before,
    int limit = 50,
    bool deleted = false,
  }) async {
    RangeError.checkValueInInterval(limit, 1, 200, 'limit');
    await _book(bookId);
    final rows = await _db.rows(
      '''
      SELECT t.id, t.version_id, t.kind, t.occurred_at, t.memo,
        e.account_id, e.minor, e.currency_code, c.scale,
        (SELECT s.category_id FROM transaction_splits s
          WHERE s.transaction_id = t.id ORDER BY s.category_id LIMIT 1) AS category_id
      FROM transactions t
      LEFT JOIN transaction_entries e ON e.transaction_id = t.id AND e.ordinal = 0
      LEFT JOIN currencies c ON c.code = e.currency_code
      WHERE t.book_id = ? AND t.deleted_at IS ${deleted ? 'NOT ' : ''}NULL
        ${before == null ? '' : 'AND (t.occurred_at, t.id) < (?, ?)'}
      ORDER BY t.occurred_at DESC, t.id DESC LIMIT ?
      ''',
      [
        bookId,
        if (before != null) ...[
          before.occurredAt.millisecondsSinceEpoch,
          before.id,
        ],
        limit,
      ],
    );
    return rows.map(_summaryRow).toList();
  }

  Future<List<String>> checkIntegrity() => _store.checkIntegrity();

  Future<PostingPlan> _plan(
    Book book,
    LedgerDraft draft,
    String id, {
    DateTime? occurredAt,
  }) async {
    final accountIds = switch (draft) {
      CashFlow() => [draft.account.accountId],
      Transfer() => [draft.from.accountId, draft.to.accountId],
      BalanceEntry() => [draft.account.accountId],
      Refund() => const <String>[],
    };
    final accounts = <String, Account>{};
    for (final accountId in accountIds.toSet()) {
      if (await _store.account(accountId) case final account?) {
        accounts[accountId] = account;
      }
    }
    final rules = PostingRules(
      book,
      accounts,
      await _store.categories(book.id),
    );
    if (draft is Refund) {
      final original = await _store.read(draft.originalId);
      if (original == null ||
          (occurredAt != null &&
              _normalize(occurredAt).isBefore(original.occurredAt))) {
        throw const LedgerException(LedgerError.invalidRefund);
      }
      final receiving = draft.receivingAccountId;
      final selected = receiving == null
          ? null
          : await _store.account(receiving);
      if (receiving != null && selected == null) {
        throw const LedgerException(LedgerError.unknownAccount);
      }
      return rules.refund(
        receivingAccount: selected,
        draft: draft,
        original: original,
        activeRefunds: await _store.activeRefunds(draft.originalId, id),
      );
    }
    final plan = rules.post(draft);
    if (draft is BalanceEntry && draft.kind == TransactionKind.opening) {
      await _checkOpening(draft.account.accountId, id);
    }
    return plan;
  }

  Future<LedgerTransaction> _mutate(
    LedgerTransaction current,
    Book book, {
    required PostingPlan plan,
    required DateTime occurredAt,
    required String? memo,
    required DateTime? deletedAt,
    required bool rewriteEntries,
  }) async {
    final entry = (
      id: current.id,
      bookId: current.bookId,
      version: _uuid.v4(),
      occurredAt: _normalize(occurredAt),
      memo: memo,
      plan: plan,
      source: current.source,
      deletedAt: deletedAt == null ? null : _normalize(deletedAt),
    );
    await _db.customStatement(
      '''
      UPDATE transactions SET version_id = ?, occurred_at = ?, memo = ?, deleted_at = ?
      WHERE id = ?
      ''',
      [
        entry.version,
        occurredAt.millisecondsSinceEpoch,
        memo,
        deletedAt?.millisecondsSinceEpoch,
        entry.id,
      ],
    );
    if (rewriteEntries) {
      await _db.customStatement(
        'DELETE FROM transaction_entries WHERE transaction_id = ?',
        [entry.id],
      );
      await _db.customStatement(
        'DELETE FROM transaction_splits WHERE transaction_id = ?',
        [entry.id],
      );
      await _store.writeEntries(entry);
    }
    await outbox.enqueue(
      entry: entry,
      book: book,
      previousVersion: current.version,
      changedAt: _clock(),
      tags: _db.schemaVersion < 4 ? const [] : await tagsForEntry(current.id),
    );
    return entry;
  }

  Future<void> _registerCurrency(Currency currency) async {
    await _db.customStatement(
      'INSERT INTO currencies (code, scale) VALUES (?, ?) ON CONFLICT(code) DO NOTHING',
      [currency.code, currency.scale],
    );
    final row = (await _db.one('SELECT scale FROM currencies WHERE code = ?', [
      currency.code,
    ]))!;
    if (row.read<int>('scale') != currency.scale) {
      throw const LedgerException(LedgerError.currencyScaleMismatch);
    }
  }

  Future<Book> _book(String id) async =>
      await _store.book(id) ??
      (throw const LedgerException(LedgerError.unknownBook));

  Future<LedgerTransaction> _entry(String id) async =>
      await _store.read(id) ??
      (throw const LedgerException(LedgerError.unknownTransaction));

  Future<LedgerTransaction> _expected(
    String id,
    String version, {
    required bool deleted,
  }) async {
    final current = await _entry(id);
    if (current.version != version) {
      throw const LedgerException(LedgerError.staleVersion);
    }
    if ((current.deletedAt != null) != deleted) {
      throw LedgerException(
        deleted
            ? LedgerError.activeTransaction
            : LedgerError.deletedTransaction,
      );
    }
    return current;
  }

  Future<void> _checkNoActiveRefund(LedgerTransaction entry) async {
    if (entry.plan.kind == TransactionKind.expense &&
        await _store.hasActiveRefund(entry.id)) {
      throw const LedgerException(LedgerError.activeRefunds);
    }
  }

  Future<void> _checkOpening(String accountId, String excludedId) async {
    if (await _store.hasOpening(accountId, excludedId)) {
      throw const LedgerException(LedgerError.duplicateOpening);
    }
  }

  static String _requiredText(String value) {
    if (value.trim().isEmpty) throw ArgumentError('Expected a non-empty value');
    return value.trim();
  }

  static DateTime _normalize(DateTime value) =>
      DateTime.fromMillisecondsSinceEpoch(
        value.millisecondsSinceEpoch,
        isUtc: true,
      );

  static String _sourceIntent(
    LedgerDraft draft,
    DateTime occurredAt,
    String? memo,
  ) {
    Map<String, Object?> accountAmount(AccountAmount amount) => {
      'accountId': amount.accountId,
      'minor': amount.amount.minor.toString(),
      'currency': amount.amount.currency.code,
      'scale': amount.amount.currency.scale,
      'rateNumerator': amount.rate?.numerator.toString(),
      'rateDenominator': amount.rate?.denominator.toString(),
    };
    List<List<String>> splits(List<Allocation> values) {
      final ordered = values.toList()
        ..sort((a, b) => a.categoryId.compareTo(b.categoryId));
      return [
        for (final item in ordered) [item.categoryId, item.minor.toString()],
      ];
    }

    return jsonEncode({
      'kind': draft.kind.name,
      'occurredAt': occurredAt.millisecondsSinceEpoch,
      'memo': memo,
      ...switch (draft) {
        CashFlow() => {
          'account': accountAmount(draft.account),
          'splits': splits(draft.allocations),
        },
        Transfer() => {
          'from': accountAmount(draft.from),
          'to': accountAmount(draft.to),
        },
        BalanceEntry() => {'account': accountAmount(draft.account)},
        Refund() => {
          'originalId': draft.originalId,
          if (draft.receivingAccountId != null)
            'receivingAccountId': draft.receivingAccountId,
          'splits': splits(draft.allocations),
        },
      },
    });
  }
}
