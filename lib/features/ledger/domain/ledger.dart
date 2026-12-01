import 'package:accounting/core/money/money.dart';

enum AccountKind { asset, liability }

enum CategoryKind { expense, income }

enum TransactionKind { expense, income, refund, transfer, opening, adjustment }

enum PostingBucket { account, expense, income, equity, exchange }

enum LedgerError {
  unknownBook,
  unknownAccount,
  unknownCategory,
  unknownTransaction,
  wrongBook,
  wrongCurrency,
  invalidAmount,
  invalidCategory,
  invalidTransfer,
  missingRate,
  invalidRate,
  invalidSplits,
  invalidRefund,
  refundLimit,
  activeRefunds,
  staleVersion,
  deletedTransaction,
  activeTransaction,
  currencyScaleMismatch,
  sourceConflict,
  duplicateOpening,
  transactionKindChange,
  invalidManagement,
  linkedTransaction,
  incompatibleMove,
  invalidBudget,
  overlappingBudget,
}

final class LedgerException implements Exception {
  const LedgerException(this.code);
  final LedgerError code;
  @override
  String toString() => 'LedgerException(${code.name})';
}

typedef Book = ({String id, String name, Currency currency});
typedef Account = ({
  String id,
  String bookId,
  String name,
  Currency currency,
  AccountKind kind,
});
typedef Category = ({String id, String bookId, String name, CategoryKind kind});
typedef SourceReference = ({String type, String key});
typedef Allocation = ({String categoryId, int minor});

final class AccountAmount {
  const AccountAmount(this.accountId, this.amount, {this.rate});
  final String accountId;
  final Money amount;
  final ExchangeRate? rate;
}

sealed class LedgerDraft {
  const LedgerDraft();
  TransactionKind get kind;
}

final class CashFlow extends LedgerDraft {
  CashFlow.expense(this.account, Iterable<Allocation> allocations)
    : allocations = List.unmodifiable(allocations),
      kind = TransactionKind.expense;

  CashFlow.income(this.account, Iterable<Allocation> allocations)
    : allocations = List.unmodifiable(allocations),
      kind = TransactionKind.income;

  final AccountAmount account;
  final List<Allocation> allocations;
  @override
  final TransactionKind kind;
}

final class Transfer extends LedgerDraft {
  const Transfer({required this.from, required this.to});
  final AccountAmount from;
  final AccountAmount to;
  @override
  TransactionKind get kind => TransactionKind.transfer;
}

final class BalanceEntry extends LedgerDraft {
  const BalanceEntry.opening(this.account) : kind = TransactionKind.opening;
  const BalanceEntry.adjustment(this.account)
    : kind = TransactionKind.adjustment;

  /// Positive increases the account's displayed balance, including liabilities.
  final AccountAmount account;
  @override
  final TransactionKind kind;
}

final class Refund extends LedgerDraft {
  Refund(
    this.originalId,
    Iterable<Allocation> allocations, {
    this.receivingAccountId,
  }) : allocations = List.unmodifiable(allocations);
  final String originalId;
  final String? receivingAccountId;
  final List<Allocation> allocations;
  @override
  TransactionKind get kind => TransactionKind.refund;
}

/// Debit is positive and credit is negative in both amount columns.
typedef Posting = ({
  PostingBucket bucket,
  String? accountId,
  Currency currency,
  int minor,
  int bookMinor,
  ExchangeRate? rate,
});
typedef ValuedAllocation = ({String categoryId, int minor, int bookMinor});

final class PostingPlan {
  PostingPlan({
    required this.kind,
    required Iterable<Posting> postings,
    Iterable<ValuedAllocation> allocations = const [],
    this.originalId,
  }) : postings = List.unmodifiable(postings),
       allocations = List.unmodifiable(allocations) {
    final total = this.postings.fold(
      BigInt.zero,
      (sum, row) => sum + BigInt.from(row.bookMinor),
    );
    if (this.postings.length < 2 || total != BigInt.zero) {
      throw StateError('Unbalanced posting plan');
    }
  }

  final TransactionKind kind;
  final List<Posting> postings;
  final List<ValuedAllocation> allocations;
  final String? originalId;
}

typedef LedgerTransaction = ({
  String id,
  String bookId,
  String version,
  DateTime occurredAt,
  String? memo,
  SourceReference? source,
  DateTime? deletedAt,
  PostingPlan plan,
});

typedef AccountBalance = ({Account account, BigInt minor});
typedef BookTotals = ({BigInt income, BigInt expense});
