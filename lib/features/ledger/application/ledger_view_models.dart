import 'package:accounting/app/bootstrap/ledger_storage.dart';
import 'package:accounting/core/money/money.dart';
import 'package:accounting/features/ledger/application/category_presets.dart';
import 'package:accounting/features/ledger/application/management_view_models.dart';
import 'package:accounting/features/ledger/data/drift_ledger_repository.dart';
import 'package:accounting/features/ledger/domain/ledger.dart';
import 'package:accounting/features/ledger/domain/ledger_management.dart';
import 'package:accounting/l10n/generated/app_localizations.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

const defaultWalletTypes = [
  WalletType.cash,
  WalletType.bank,
  WalletType.wechat,
  WalletType.alipay,
  WalletType.creditCard,
];

CatalogSeed defaultCatalog(String language) {
  final strings = lookupAppLocalizations(Locale(language));
  return (
    name: strings.bookName,
    currency: Currency('CNY', 2),
    accounts: [
      for (final name in [
        strings.cash,
        strings.bank,
        strings.wechat,
        strings.alipay,
      ])
        (name: name, kind: AccountKind.asset),
      (name: strings.creditCard, kind: AccountKind.liability),
    ],
    categories: defaultCategoryPresets(language),
  );
}

final ledgerCatalogProvider = FutureProvider.family<LedgerCatalog, String>((
  ref,
  language,
) {
  ref.watch(catalogRevisionProvider);
  return ref
      .watch(ledgerRepositoryProvider)
      .openCatalog(
        defaultCatalog(language),
        initialWalletTypes: defaultWalletTypes,
      );
});

final ledgerRevisionProvider = NotifierProvider<LedgerRevision, int>(
  LedgerRevision.new,
);
final extensionRevisionProvider = NotifierProvider<LedgerRevision, int>(
  LedgerRevision.new,
);

class LedgerRevision extends Notifier<int> {
  @override
  int build() => 0;

  void changed() => state++;
}

typedef ActivityQuery = ({String bookId, TransactionCursor? before});

const ledgerPageSize = 30;

final ledgerActivityProvider = FutureProvider.autoDispose
    .family<LedgerActivityPage, ActivityQuery>((ref, query) {
      ref.watch(ledgerRevisionProvider);
      return ref
          .watch(ledgerRepositoryProvider)
          .activityPage(
            query.bookId,
            before: query.before,
            pageSize: ledgerPageSize,
          );
    });

final ledgerDetailsProvider = FutureProvider.autoDispose
    .family<LedgerTransaction?, String>((ref, id) {
      ref.watch(ledgerRevisionProvider);
      return ref.watch(ledgerRepositoryProvider).find(id);
    });

final entryRefundCapacityProvider = FutureProvider.autoDispose
    .family<bool, String>((ref, id) async {
      ref.watch(ledgerRevisionProvider);
      final remaining = await ref
          .watch(ledgerRepositoryProvider)
          .refundCapacity(id);
      return remaining.values.any((minor) => minor > 0);
    });

final ledgerMonthProvider = FutureProvider.autoDispose
    .family<BookTotals, String>((ref, bookId) {
      ref.watch(ledgerRevisionProvider);
      final now = DateTime.now();
      return ref
          .watch(ledgerRepositoryProvider)
          .totals(
            bookId,
            start: DateTime(now.year, now.month),
            end: calendarDay(now).end,
          );
    });

final entryActionsProvider = Provider<EntryActions>(
  (ref) => EntryActions(
    ref.watch(ledgerRepositoryProvider),
    () => ref.read(ledgerRevisionProvider.notifier).changed(),
  ),
);

final class EntryActions {
  const EntryActions(this.repository, this.changed);
  final DriftLedgerRepository repository;
  final VoidCallback changed;

  Future<LedgerTransaction> remove(LedgerTransaction entry) async {
    final result = await repository.delete(
      entry.id,
      expectedVersion: entry.version,
    );
    changed();
    return result;
  }

  Future<LedgerTransaction> restore(LedgerTransaction entry) async {
    final result = await repository.restore(
      entry.id,
      expectedVersion: entry.version,
    );
    changed();
    return result;
  }
}
