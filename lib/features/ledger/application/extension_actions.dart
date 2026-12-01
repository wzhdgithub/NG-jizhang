import 'package:accounting/app/bootstrap/ledger_storage.dart';
import 'package:accounting/features/backup/application/backup_actions.dart';
import 'package:accounting/features/backup/data/ledger_backups.dart';
import 'package:accounting/features/ledger/application/ledger_view_models.dart';
import 'package:accounting/features/ledger/data/drift_ledger_repository.dart';
import 'package:accounting/features/ledger/domain/ledger.dart';
import 'package:accounting/features/ledger/domain/ledger_extensions.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

const recurringChannel = MethodChannel('dev.localfinance.accounting/recurring');
const receiptChannel = MethodChannel('dev.localfinance.accounting/receipt');
final productionRecurringProvider = Provider<bool>((ref) => false);

final recurringScheduleProblemProvider =
    NotifierProvider<RecurringScheduleProblem, bool>(
      RecurringScheduleProblem.new,
    );

class RecurringScheduleProblem extends Notifier<bool> {
  @override
  bool build() => false;
  void report(bool failed) => state = failed;
}

final extensionRevisionProvider = NotifierProvider<LedgerRevision, int>(
  LedgerRevision.new,
);

final templatesProvider = FutureProvider.autoDispose
    .family<List<StoredEntryPreset>, String>((ref, book) {
      ref.watch(extensionRevisionProvider);
      return ref.watch(ledgerRepositoryProvider).templates(book);
    });
final recurringRulesProvider = FutureProvider.autoDispose
    .family<List<RecurringRule>, String>((ref, book) {
      ref.watch(extensionRevisionProvider);
      return ref.watch(ledgerRepositoryProvider).recurringRules(book);
    });
final reimbursementsProvider = FutureProvider.autoDispose
    .family<List<Reimbursement>, String>((ref, book) {
      ref.watch(extensionRevisionProvider);
      ref.watch(ledgerRevisionProvider);
      return ref.watch(ledgerRepositoryProvider).reimbursements(book);
    });
final reimbursementProvider = FutureProvider.autoDispose
    .family<Reimbursement?, String>((ref, id) {
      ref.watch(extensionRevisionProvider);
      ref.watch(ledgerRevisionProvider);
      return ref.watch(ledgerRepositoryProvider).reimbursement(id);
    });
final billAttachmentsProvider = FutureProvider.autoDispose
    .family<List<BillAttachment>, String>((ref, id) {
      ref.watch(extensionRevisionProvider);
      return ref.watch(ledgerRepositoryProvider).attachments(id);
    });

final extensionActionsProvider = Provider<ExtensionActions>(
  (ref) => ExtensionActions(
    ref.watch(ledgerRepositoryProvider),
    () => ref.read(extensionRevisionProvider.notifier).changed(),
    () => ref.read(ledgerRevisionProvider.notifier).changed(),
    ref.watch(productionRecurringProvider),
    (failed) =>
        ref.read(recurringScheduleProblemProvider.notifier).report(failed),
    () => ref.read(ledgerBackupsProvider.future),
  ),
);

final class ExtensionActions {
  ExtensionActions(
    this._repo,
    this._changed,
    this._ledgerChanged,
    this._native,
    this._report,
    this._backups,
  );
  final DriftLedgerRepository _repo;
  final void Function() _changed;
  final void Function() _ledgerChanged;
  final bool _native;
  final void Function(bool) _report;
  final Future<LedgerBackups> Function() _backups;
  Future<void> _scheduled = Future.value();

  Future<void> saveTemplate(LedgerTransaction bill, String name) async {
    await _repo.saveTemplate(bill.bookId, name, EntryBlueprint.fromBill(bill));
    _changed();
  }

  Future<void> removeTemplate(String book, String id) async {
    await _repo.removeTemplate(book, id);
    _changed();
  }

  Future<void> saveRecurring({
    required String name,
    required String book,
    required EntryBlueprint entry,
    required RecurringInterval interval,
    required DateTime next,
    required bool enabled,
    required bool remind,
    RecurringRule? previous,
  }) async {
    if (_native && remind) {
      await recurringChannel.invokeMethod<void>('requestNotifications');
    }
    await _repo.saveRecurringRule(
      bookId: book,
      name: name,
      entry: entry,
      interval: interval,
      next: next,
      enabled: enabled,
      remind: remind,
      previous: previous,
    );
    _changed();
    await runRecurring();
  }

  Future<void> removeRecurring(String book, String id) async {
    await _repo.removeRecurringRule(book, id);
    _changed();
    await runRecurring();
  }

  Future<void> runRecurring({bool refreshExternal = false}) {
    _scheduled = _scheduled.then((_) => _run(refreshExternal));
    return _scheduled;
  }

  Future<void> _run(bool refreshExternal) async {
    try {
      await _refreshSchedule(refreshExternal);
      _report(false);
    } on Exception {
      _report(true);
    } on StateError {
      _report(true);
    }
  }

  Future<void> _refreshSchedule(bool refreshExternal) async {
    final result = await _repo.generateDue(DateTime.now());
    _changed();
    if (refreshExternal || result.entered > 0) _ledgerChanged();
    if (_native) {
      await recurringChannel.invokeMethod<void>('schedule', {
        'next': await nextForegroundMaintenance(result.next, await _backups()),
        'notices': result.reminders,
      });
    }
  }

  Future<void> markReimbursement(LedgerTransaction bill) async {
    await _repo.markReimbursement(bill);
    _changed();
    _ledgerChanged();
  }

  Future<void> removeReimbursement(String id) async {
    await _repo.removeReimbursement(id);
    _changed();
    _ledgerChanged();
  }

  Future<void> recordReimbursement({
    required String id,
    required String attempt,
    required String account,
    required int minor,
    required DateTime date,
  }) async {
    await _repo.recordReimbursement(
      id: id,
      attempt: attempt,
      receivingAccount: account,
      minor: minor,
      occurredAt: date,
    );
    _ledgerChanged();
  }

  Future<bool> importAttachment(String id) async {
    final bytes = await receiptChannel.invokeMapMethod<String, Uint8List>(
      'pick',
    );
    if (bytes == null) return false;
    await _repo.addAttachment(id, (
      image: bytes['image']!,
      thumbnail: bytes['thumbnail']!,
    ));
    _changed();
    return true;
  }

  Future<Uint8List?> attachmentImage(String bill, String id) =>
      _repo.attachmentImage(bill, id);

  Future<void> removeAttachment(String bill, String id) async {
    await _repo.removeAttachment(bill, id);
    _changed();
  }
}
