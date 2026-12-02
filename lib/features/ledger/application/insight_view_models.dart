import 'package:accounting/app/bootstrap/ledger_storage.dart';
import 'package:accounting/features/ledger/application/ledger_view_models.dart';
import 'package:accounting/features/ledger/application/management_view_models.dart';
import 'package:accounting/features/ledger/data/drift_ledger_repository.dart';
import 'package:accounting/features/ledger/domain/insight_models.dart';
import 'package:accounting/features/ledger/domain/ledger_management.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

typedef ReportRequest = ({
  ReportScope scope,
  DateRange range,
  ReportGrain grain,
});

final ledgerReportProvider = FutureProvider.autoDispose
    .family<LedgerReport, ReportRequest>((ref, request) {
      ref.watch(ledgerRevisionProvider);
      ref.watch(catalogRevisionProvider);
      return ref
          .watch(ledgerRepositoryProvider)
          .report(
            request.scope,
            request.range,
            request.grain,
            asOf: DateTime.now(),
          );
    });

final budgetRevisionProvider = NotifierProvider<LedgerRevision, int>(
  LedgerRevision.new,
);

final budgetsProvider = FutureProvider.autoDispose
    .family<List<BudgetStatus>, String>((ref, bookId) {
      ref.watch(ledgerRevisionProvider);
      ref.watch(budgetRevisionProvider);
      ref.watch(catalogRevisionProvider);
      return ref
          .watch(ledgerRepositoryProvider)
          .budgets(bookId, DateTime.now());
    });

final budgetActionsProvider = Provider<BudgetActions>(
  (ref) => BudgetActions(
    ref.watch(ledgerRepositoryProvider),
    () => ref.read(budgetRevisionProvider.notifier).changed(),
  ),
);

final class BudgetActions {
  const BudgetActions(this._repository, this._changed);
  final DriftLedgerRepository _repository;
  final void Function() _changed;

  Future<void> save({
    required String bookId,
    required String? categoryId,
    required DateRange range,
    required int minor,
    required bool monthly,
    required bool rollover,
    BudgetPlan? previous,
  }) async {
    await _repository.saveBudget(
      bookId: bookId,
      categoryId: categoryId,
      range: range,
      minor: minor,
      monthly: monthly,
      rollover: rollover,
      previous: previous,
    );
    _changed();
  }

  Future<void> remove(BudgetPlan plan) async {
    await _repository.deleteBudget(plan);
    _changed();
  }
}
