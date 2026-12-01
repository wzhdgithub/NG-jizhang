import 'package:accounting/core/money/money.dart';
import 'package:accounting/features/ledger/domain/ledger.dart';

/// Pure accounting rules. The caller provides records read in the write transaction.
final class PostingRules {
  const PostingRules(this.book, this.accounts, this.categories);

  final Book book;
  final Map<String, Account> accounts;
  final Map<String, Category> categories;

  PostingPlan post(LedgerDraft draft) => switch (draft) {
    CashFlow() => _flow(draft),
    Transfer() => _transfer(draft),
    BalanceEntry() => _balance(draft),
    Refund() => throw const LedgerException(LedgerError.invalidRefund),
  };

  PostingPlan refund({
    required Refund draft,
    required LedgerTransaction original,
    required Iterable<ValuedAllocation> activeRefunds,
    Account? receivingAccount,
  }) {
    if (original.bookId != book.id ||
        original.plan.kind != TransactionKind.expense ||
        original.deletedAt != null) {
      throw const LedgerException(LedgerError.invalidRefund);
    }
    final account = original.plan.postings.firstWhere(
      (row) => row.bucket == PostingBucket.account,
    );
    if (receivingAccount != null &&
        (receivingAccount.bookId != book.id ||
            receivingAccount.currency != account.currency)) {
      throw const LedgerException(LedgerError.invalidRefund);
    }
    final originalByCategory = {
      for (final item in original.plan.allocations) item.categoryId: item,
    };
    final used = <String, (BigInt, BigInt)>{};
    for (final item in activeRefunds) {
      final (minor, value) =
          used[item.categoryId] ?? (BigInt.zero, BigInt.zero);
      used[item.categoryId] = (
        minor + BigInt.from(item.minor),
        value + BigInt.from(item.bookMinor),
      );
    }

    final requested = _validatedAllocations(
      draft.allocations,
      CategoryKind.expense,
    );
    final allocations = <ValuedAllocation>[];
    for (final item in requested) {
      final base = originalByCategory[item.categoryId];
      if (base == null) throw const LedgerException(LedgerError.invalidRefund);
      final (minor, value) =
          used[item.categoryId] ?? (BigInt.zero, BigInt.zero);
      final next = minor + BigInt.from(item.minor);
      if (next > BigInt.from(base.minor)) {
        throw const LedgerException(LedgerError.refundLimit);
      }

      // Cumulative rounding reaches the full original value on the final refund.
      final target = roundRatio(
        next * BigInt.from(base.bookMinor),
        BigInt.from(base.minor),
      );
      final delta = target > value ? target - value : BigInt.zero;
      allocations.add((
        categoryId: item.categoryId,
        minor: item.minor,
        bookMinor: checkedMinor(delta),
      ));
    }

    final nativeTotal = _sum(allocations.map((item) => item.minor));
    final baseTotal = _sum(allocations.map((item) => item.bookMinor));
    return PostingPlan(
      kind: TransactionKind.refund,
      originalId: draft.originalId,
      allocations: allocations,
      postings: [
        (
          bucket: PostingBucket.account,
          accountId: receivingAccount?.id ?? account.accountId,
          currency: account.currency,
          minor: nativeTotal,
          bookMinor: baseTotal,
          rate: account.rate,
        ),
        _internal(
          PostingBucket.expense,
          account.currency,
          -nativeTotal,
          -baseTotal,
        ),
      ],
    );
  }

  PostingPlan _flow(CashFlow draft) {
    final kind = draft.kind == TransactionKind.expense
        ? CategoryKind.expense
        : CategoryKind.income;
    final positive = kind == CategoryKind.income;
    final cash = _account(draft.account, positive ? 1 : -1);
    final splits = _validatedAllocations(draft.allocations, kind);
    if (_sum(splits.map((split) => split.minor)) !=
        draft.account.amount.minor) {
      throw const LedgerException(LedgerError.invalidSplits);
    }
    // Convert cumulative amounts in stable category order to conserve the book total.
    var cumulative = 0;
    var previous = 0;
    final valued = <ValuedAllocation>[];
    for (final split in splits) {
      cumulative += split.minor;
      final converted = cash.rate!
          .convert(Money(cash.currency, cumulative), book.currency)
          .minor;
      valued.add((
        categoryId: split.categoryId,
        minor: split.minor,
        bookMinor: converted - previous,
      ));
      previous = converted;
    }
    return PostingPlan(
      kind: draft.kind,
      postings: [
        cash,
        _internal(
          positive ? PostingBucket.income : PostingBucket.expense,
          cash.currency,
          -cash.minor,
          -cash.bookMinor,
        ),
      ],
      allocations: valued,
    );
  }

  PostingPlan _transfer(Transfer draft) {
    if (draft.from.accountId == draft.to.accountId) {
      throw const LedgerException(LedgerError.invalidTransfer);
    }
    final from = _account(draft.from, -1);
    final to = _account(draft.to, 1);
    if (from.currency == to.currency &&
        (from.minor != -to.minor || from.rate != to.rate)) {
      throw const LedgerException(LedgerError.invalidTransfer);
    }
    final difference = -(from.bookMinor + to.bookMinor);
    return PostingPlan(
      kind: draft.kind,
      postings: [
        from,
        to,
        if (difference != 0)
          _internal(
            PostingBucket.exchange,
            book.currency,
            difference,
            difference,
          ),
      ],
    );
  }

  PostingPlan _balance(BalanceEntry draft) {
    final account = accounts[draft.account.accountId];
    if (account == null) {
      throw const LedgerException(LedgerError.unknownAccount);
    }
    final posting = _account(
      draft.account,
      account.kind == AccountKind.asset ? 1 : -1,
      signed: true,
    );
    return PostingPlan(
      kind: draft.kind,
      postings: [
        posting,
        _internal(
          PostingBucket.equity,
          posting.currency,
          -posting.minor,
          -posting.bookMinor,
        ),
      ],
    );
  }

  Posting _account(AccountAmount input, int side, {bool signed = false}) {
    final account = accounts[input.accountId];
    if (account == null) {
      throw const LedgerException(LedgerError.unknownAccount);
    }
    if (account.bookId != book.id) {
      throw const LedgerException(LedgerError.wrongBook);
    }
    if (account.currency != input.amount.currency) {
      throw const LedgerException(LedgerError.wrongCurrency);
    }
    if (input.amount.minor == 0 || (!signed && input.amount.minor < 0)) {
      throw const LedgerException(LedgerError.invalidAmount);
    }
    final sameCurrency = input.amount.currency == book.currency;
    final rate = input.rate ?? (sameCurrency ? ExchangeRate.identity : null);
    if (rate == null) throw const LedgerException(LedgerError.missingRate);
    if (sameCurrency && rate != ExchangeRate.identity) {
      throw const LedgerException(LedgerError.invalidRate);
    }
    return (
      bucket: PostingBucket.account,
      accountId: account.id,
      currency: account.currency,
      minor: input.amount.minor * side,
      bookMinor: rate.convert(input.amount, book.currency).minor * side,
      rate: rate,
    );
  }

  List<Allocation> _validatedAllocations(
    List<Allocation> items,
    CategoryKind kind,
  ) {
    if (items.isEmpty) throw const LedgerException(LedgerError.invalidSplits);
    final seen = <String>{};
    for (final item in items) {
      if (item.minor <= 0 || !seen.add(item.categoryId)) {
        throw const LedgerException(LedgerError.invalidSplits);
      }
      final category = categories[item.categoryId];
      if (category == null) {
        throw const LedgerException(LedgerError.unknownCategory);
      }
      if (category.bookId != book.id) {
        throw const LedgerException(LedgerError.wrongBook);
      }
      if (category.kind != kind) {
        throw const LedgerException(LedgerError.invalidCategory);
      }
    }
    return items.toList()
      ..sort((left, right) => left.categoryId.compareTo(right.categoryId));
  }

  int _sum(Iterable<int> values) => checkedMinor(
    values.fold(BigInt.zero, (sum, value) => sum + BigInt.from(value)),
  );

  Posting _internal(
    PostingBucket bucket,
    Currency currency,
    int minor,
    int bookMinor,
  ) => (
    bucket: bucket,
    accountId: null,
    currency: currency,
    minor: minor,
    bookMinor: bookMinor,
    rate: null,
  );
}
