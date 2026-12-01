import 'package:accounting/core/money/money.dart';
import 'package:accounting/features/ledger/data/ledger_store.dart';
import 'package:accounting/features/ledger/domain/ledger.dart';
import 'package:accounting/features/ledger/domain/posting_rules.dart';

Future<void> validateSyncPostings(
  LedgerStore store,
  LedgerTransaction entry,
  LedgerTransaction? current,
) async {
  final book = (await store.book(entry.bookId))!;
  final plan = entry.plan;
  final accounts = <String, Account>{};
  final cash = plan.postings
      .where((item) => item.bucket == PostingBucket.account)
      .toList();
  for (final posting in cash) {
    final id = posting.accountId;
    final account = id == null ? null : await store.account(id);
    if (account == null ||
        account.bookId != book.id ||
        account.currency != posting.currency) {
      throw const LedgerException(LedgerError.unknownAccount);
    }
    accounts[account.id] = account;
  }
  final categories = await store.categories(book.id);
  if (current != null &&
      (current.bookId != entry.bookId ||
          current.plan.kind != plan.kind ||
          current.plan.originalId != plan.originalId ||
          current.source != entry.source)) {
    throw const LedgerException(LedgerError.transactionKindChange);
  }
  if (plan.kind == TransactionKind.expense &&
      (entry.deletedAt != null ||
          (current != null && !samePlan(current.plan, plan))) &&
      await store.hasActiveRefund(entry.id)) {
    throw const LedgerException(LedgerError.activeRefunds);
  }
  if (plan.kind == TransactionKind.opening &&
      entry.deletedAt == null &&
      await store.hasOpening(cash.single.accountId!, entry.id)) {
    throw const LedgerException(LedgerError.duplicateOpening);
  }
  final rules = PostingRules(book, accounts, categories);
  final allocations = plan.allocations.map(
    (row) => (categoryId: row.categoryId, minor: row.minor),
  );

  AccountAmount amount(Posting row, int minor) =>
      AccountAmount(row.accountId!, Money(row.currency, minor), rate: row.rate);
  final first = cash.first;
  switch (plan.kind) {
    case TransactionKind.refund:
      final parent = await store.read(plan.originalId!);
      if (parent == null) {
        throw const LedgerException(LedgerError.invalidRefund);
      }
      final original = parent.plan.postings.first;
      final receiving = first.accountId == original.accountId
          ? null
          : accounts[first.accountId];
      if (receiving != null && entry.source?.type != 'reimbursement') {
        throw const LedgerException(LedgerError.invalidRefund);
      }
      if (entry.deletedAt == null) {
        final expected = rules.refund(
          draft: Refund(parent.id, allocations),
          original: parent,
          activeRefunds: await store.activeRefunds(parent.id, entry.id),
          receivingAccount: receiving,
        );
        if (!samePlan(plan, expected)) {
          throw const LedgerException(LedgerError.invalidRefund);
        }
      } else {
        // A retained tombstone can predate edits to the original. It has no balance effect.
        if (cash.length != 1 ||
            plan.postings.length != 2 ||
            plan.postings.last.bucket != PostingBucket.expense ||
            plan.allocations.isEmpty) {
          throw const LedgerException(LedgerError.invalidRefund);
        }
      }
      return;
    case TransactionKind.expense:
    case TransactionKind.income:
    case TransactionKind.transfer:
    case TransactionKind.opening:
    case TransactionKind.adjustment:
      final balance =
          first.minor *
          (accounts[first.accountId]?.kind == AccountKind.liability ? -1 : 1);
      final draft = switch (plan.kind) {
        TransactionKind.expense => CashFlow.expense(
          amount(first, first.minor.abs()),
          allocations,
        ),
        TransactionKind.income => CashFlow.income(
          amount(first, first.minor.abs()),
          allocations,
        ),
        TransactionKind.transfer => Transfer(
          from: amount(first, first.minor.abs()),
          to: amount(cash.last, cash.last.minor),
        ),
        TransactionKind.opening => BalanceEntry.opening(amount(first, balance)),
        TransactionKind.adjustment => BalanceEntry.adjustment(
          amount(first, balance),
        ),
        TransactionKind.refund => throw const LedgerException(
          LedgerError.invalidRefund,
        ),
      };
      if (!samePlan(plan, rules.post(draft))) {
        throw const LedgerException(LedgerError.invalidAmount);
      }
  }
}

bool samePlan(PostingPlan a, PostingPlan b) =>
    a.kind == b.kind &&
    a.originalId == b.originalId &&
    a.postings.length == b.postings.length &&
    a.postings.indexed.every((value) => value.$2 == b.postings[value.$1]) &&
    a.allocations.length == b.allocations.length &&
    a.allocations.toSet().containsAll(b.allocations);
