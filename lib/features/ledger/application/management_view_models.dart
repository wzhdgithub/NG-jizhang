import 'package:accounting/app/bootstrap/ledger_storage.dart';
import 'package:accounting/core/money/money.dart';
import 'package:accounting/features/ledger/application/category_presets.dart';
import 'package:accounting/features/ledger/application/ledger_view_models.dart';
import 'package:accounting/features/ledger/data/drift_ledger_repository.dart';
import 'package:accounting/features/ledger/domain/ledger.dart';
import 'package:accounting/features/ledger/domain/ledger_management.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final catalogRevisionProvider = NotifierProvider<LedgerRevision, int>(
  LedgerRevision.new,
);

final catalogForBookProvider = FutureProvider.autoDispose
    .family<LedgerCatalog, String>((ref, id) {
      ref.watch(catalogRevisionProvider);
      return ref.watch(ledgerRepositoryProvider).catalogForBook(id);
    });

final bookProfilesProvider = FutureProvider.autoDispose<List<BookProfile>>((
  ref,
) {
  ref.watch(catalogRevisionProvider);
  return ref.watch(ledgerRepositoryProvider).bookProfiles();
});

final bookTagsProvider = FutureProvider.autoDispose
    .family<List<LedgerTag>, String>((ref, id) {
      ref.watch(catalogRevisionProvider);
      return ref.watch(ledgerRepositoryProvider).tags(id);
    });

final entryTagsProvider = FutureProvider.autoDispose
    .family<List<LedgerTag>, String>((ref, id) {
      ref.watch(ledgerRevisionProvider);
      ref.watch(catalogRevisionProvider);
      return ref.watch(ledgerRepositoryProvider).tagsForEntry(id);
    });

final entryMovedProvider = FutureProvider.autoDispose.family<bool, String>((
  ref,
  id,
) {
  ref.watch(ledgerRevisionProvider);
  return ref.watch(ledgerRepositoryProvider).movedFrom(id);
});

typedef SearchRequest = ({ActivityFilter filter, ActivityCursor? after});
final activitySearchProvider = FutureProvider.autoDispose
    .family<List<ActivityHit>, SearchRequest>((ref, request) {
      ref.watch(ledgerRevisionProvider);
      ref.watch(catalogRevisionProvider);
      return ref
          .watch(ledgerRepositoryProvider)
          .searchActivity(request.filter, after: request.after);
    });

typedef CalendarRequest = ({String bookId, DateTime month});
final calendarTotalsProvider = FutureProvider.autoDispose
    .family<Map<int, BookTotals>, CalendarRequest>((ref, request) {
      ref.watch(ledgerRevisionProvider);
      return ref
          .watch(ledgerRepositoryProvider)
          .totalsByDay(request.bookId, request.month);
    });

typedef SummaryRequest = ({String bookId, DateRange range});
final rangeTotalsProvider = FutureProvider.autoDispose
    .family<BookTotals, SummaryRequest>((ref, request) {
      ref.watch(ledgerRevisionProvider);
      return ref
          .watch(ledgerRepositoryProvider)
          .totals(
            request.bookId,
            start: request.range.start,
            end: request.range.end,
          );
    });

final crossBookTotalsProvider = FutureProvider.autoDispose
    .family<Map<Currency, BookTotals>, DateRange>((ref, range) {
      ref.watch(ledgerRevisionProvider);
      ref.watch(catalogRevisionProvider);
      return ref.watch(ledgerRepositoryProvider).totalsAcrossBooks(range);
    });

final portfolioProvider = FutureProvider.autoDispose.family<Portfolio, String>((
  ref,
  bookId,
) {
  ref.watch(ledgerRevisionProvider);
  ref.watch(catalogRevisionProvider);
  return ref.watch(ledgerRepositoryProvider).portfolio(bookId);
});

final managementActionsProvider = Provider<ManagementActions>(
  (ref) => ManagementActions(
    ref.watch(ledgerRepositoryProvider),
    () => ref.read(catalogRevisionProvider.notifier).changed(),
    () => ref.read(ledgerRevisionProvider.notifier).changed(),
  ),
);

final class ManagementActions {
  const ManagementActions(
    this._repository,
    this._catalogChanged,
    this._ledgerChanged,
  );
  final DriftLedgerRepository _repository;
  final void Function() _catalogChanged;
  final void Function() _ledgerChanged;

  Future<void> selectBook(String id) async {
    await _repository.activateBook(id);
    _catalogChanged();
  }

  Future<void> saveBook({
    String? id,
    required String name,
    required Currency currency,
    required BookPurpose purpose,
    required LedgerDecoration decoration,
    required String language,
  }) async {
    if (id == null) {
      await _repository.createManagedBook(
        name: name,
        currency: currency,
        purpose: purpose,
        decoration: decoration,
        seed: defaultCatalog(language),
        walletTypes: defaultWalletTypes,
      );
    } else {
      await _repository.saveBook(
        id: id,
        name: name,
        currency: currency,
        purpose: purpose,
        decoration: decoration,
      );
    }
    _catalogChanged();
  }

  Future<void> saveWallet({
    required String bookId,
    String? id,
    required Currency currency,
    required WalletSettings settings,
    Money? opening,
  }) async {
    await _repository.saveWallet(
      bookId: bookId,
      id: id,
      currency: currency,
      settings: settings,
      opening: opening,
      occurredAt: DateTime.now(),
    );
    _catalogChanged();
    if (opening != null) _ledgerChanged();
  }

  Future<void> calibrate(String id, Money target, String? memo) async {
    await _repository.calibrateWallet(
      id: id,
      target: target,
      occurredAt: DateTime.now(),
      memo: memo,
    );
    _ledgerChanged();
  }

  Future<void> saveCategory({
    required String bookId,
    String? id,
    required String name,
    required CategoryKind kind,
    String? parentId,
    required int position,
    required bool hidden,
    required bool archived,
    required LedgerDecoration decoration,
  }) async {
    await _repository.saveCategory(
      bookId: bookId,
      id: id,
      name: name,
      kind: kind,
      parentId: parentId,
      position: position,
      hidden: hidden,
      archived: archived,
      decoration: decoration,
    );
    _catalogChanged();
  }

  Future<int> addCategoryPresets(String bookId, String language) async {
    final added = await _repository.addCategoryPresets(
      bookId,
      defaultCategoryPresets(language),
    );
    if (added > 0) _catalogChanged();
    return added;
  }

  Future<void> removeCategory(String bookId, String id) async {
    await _repository.removeCategory(bookId, id);
    _catalogChanged();
  }

  Future<void> merge(String bookId, String source, String destination) async {
    await _repository.mergeCategories(bookId, source, destination);
    _catalogChanged();
  }

  Future<void> saveTag(
    String bookId,
    String name, {
    String? id,
    bool archived = false,
  }) async {
    await _repository.saveTag(bookId, name, id: id, archived: archived);
    _catalogChanged();
  }

  Future<void> removeTag(String bookId, String id) async {
    await _repository.removeTag(bookId, id);
    _catalogChanged();
  }

  Future<void> setTags(EntrySelection selection, Set<String> ids) async {
    await _repository.setEntryTags(selection, ids);
    _ledgerChanged();
  }

  Future<void> batchRemove(Iterable<EntrySelection> entries) async {
    await _repository.batchRemove(entries);
    _ledgerChanged();
  }

  Future<void> batchEdit(
    Iterable<EntrySelection> entries, {
    String? category,
    String? wallet,
    String? memo,
    DateTime? date,
  }) async {
    await _repository.batchEdit(
      entries,
      categoryId: category,
      accountId: wallet,
      memo: memo,
      occurredAt: date,
    );
    _ledgerChanged();
  }

  Future<void> move(Iterable<EntrySelection> entries, String bookId) async {
    await _repository.moveEntries(entries, bookId);
    _ledgerChanged();
    _catalogChanged();
  }
}
