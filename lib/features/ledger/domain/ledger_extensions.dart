import 'dart:convert';

import 'package:accounting/core/money/money.dart';
import 'package:accounting/features/ledger/domain/ledger.dart';

enum RecurringInterval { daily, weekly, monthly, yearly }

/// Calculate from the original day so a shorter month never shifts later dates.
DateTime occurrenceAt(DateTime seed, RecurringInterval interval, int index) {
  final local = seed.toLocal();
  final day = switch (interval) {
    RecurringInterval.daily => DateTime(
      local.year,
      local.month,
      local.day + index,
    ),
    RecurringInterval.weekly => DateTime(
      local.year,
      local.month,
      local.day + index * 7,
    ),
    RecurringInterval.monthly => DateTime(local.year, local.month + index),
    RecurringInterval.yearly => DateTime(local.year + index, local.month),
  };
  final monthBased =
      interval == RecurringInterval.monthly ||
      interval == RecurringInterval.yearly;
  final last = DateTime(day.year, day.month + 1, 0).day;
  return DateTime(
    day.year,
    day.month,
    monthBased ? local.day.clamp(1, last) : day.day,
    local.hour,
    local.minute,
    local.second,
    local.millisecond,
  );
}

typedef StoredEntryPreset = ({String id, String name, EntryBlueprint entry});
typedef RecurringRule = ({
  String id,
  String bookId,
  String name,
  EntryBlueprint entry,
  RecurringInterval interval,
  DateTime next,
  bool enabled,
  bool remind,
  bool blocked,
  int revision,
});
typedef RecurringRun = ({int entered, int reminders, DateTime? next});
typedef Reimbursement = ({
  LedgerTransaction bill,
  int remainingMinor,
  int paidMinor,
  List<LedgerTransaction> receipts,
});

/// A financial snapshot shared by templates and recurrence, independent of the UI.
final class EntryBlueprint {
  EntryBlueprint({
    required this.kind,
    required this.account,
    required Iterable<Allocation> allocations,
    this.memo,
  }) : allocations = List.unmodifiable(allocations) {
    if (kind != TransactionKind.expense && kind != TransactionKind.income) {
      throw const LedgerException(LedgerError.invalidManagement);
    }
  }

  factory EntryBlueprint.fromBill(LedgerTransaction bill) {
    final leg = bill.plan.postings.singleWhere(
      (p) => p.bucket == PostingBucket.account,
    );
    return EntryBlueprint(
      kind: bill.plan.kind,
      account: AccountAmount(
        leg.accountId!,
        Money(leg.currency, leg.minor.abs()),
        rate: leg.rate,
      ),
      allocations: bill.plan.allocations.map(
        (item) => (categoryId: item.categoryId, minor: item.minor),
      ),
      memo: bill.memo,
    );
  }

  factory EntryBlueprint.decode(String source) {
    final data = jsonDecode(source) as Map<String, dynamic>;
    final rate = data['rate'] as List<dynamic>?;
    return EntryBlueprint(
      kind: TransactionKind.values.byName(data['kind'] as String),
      account: AccountAmount(
        data['account'] as String,
        Money(
          Currency(data['currency'] as String, data['scale'] as int),
          data['minor'] as int,
        ),
        rate: rate == null
            ? null
            : ExchangeRate(
                BigInt.parse(rate[0] as String),
                BigInt.parse(rate[1] as String),
              ),
      ),
      allocations: (data['allocations'] as List<dynamic>).map((row) {
        final item = row as List<dynamic>;
        return (categoryId: item[0] as String, minor: item[1] as int);
      }),
      memo: data['memo'] as String?,
    );
  }

  final TransactionKind kind;
  final AccountAmount account;
  final List<Allocation> allocations;
  final String? memo;

  CashFlow toDraft() => switch (kind) {
    TransactionKind.expense => CashFlow.expense(account, allocations),
    _ => CashFlow.income(account, allocations),
  };

  String encode() => jsonEncode({
    'kind': kind.name,
    'account': account.accountId,
    'currency': account.amount.currency.code,
    'scale': account.amount.currency.scale,
    'minor': account.amount.minor,
    'rate': account.rate == null
        ? null
        : [
            account.rate!.numerator.toString(),
            account.rate!.denominator.toString(),
          ],
    'allocations': [
      for (final item in allocations) [item.categoryId, item.minor],
    ],
    'memo': memo,
  });
}
