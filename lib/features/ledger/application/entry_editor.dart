import 'dart:async';
import 'dart:convert';

import 'package:accounting/core/money/amount_expression.dart';
import 'package:accounting/core/money/money.dart';
import 'package:accounting/features/ledger/application/ledger_view_models.dart';
import 'package:accounting/features/ledger/data/drift_ledger_repository.dart';
import 'package:accounting/features/ledger/domain/ledger.dart';
import 'package:flutter/foundation.dart' show ChangeNotifier;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

enum EditorMode { create, edit, refund }

enum EditorIssue { amount, selection, rate }

final class EditorInputException implements Exception {
  const EditorInputException(this.issue);
  final EditorIssue issue;
}

typedef EditorRequest = ({EditorMode mode, String? id, String language});
typedef EditorKey = ({String bookId, String scope});

final draftPersistenceProvider = Provider<DraftPersistence>(
  (ref) => DraftPersistence(ref.watch(entryActionsProvider).repository),
);

final editorProvider = FutureProvider.autoDispose
    .family<EntryEditor?, EditorRequest>((ref, request) async {
      final actions = ref.watch(entryActionsProvider);
      final persistence = ref.watch(draftPersistenceProvider);
      final catalog = await ref.watch(
        ledgerCatalogProvider(request.language).future,
      );
      final anchor = request.id == null
          ? null
          : await actions.repository.find(request.id!);
      if (request.mode != EditorMode.create &&
          (anchor == null ||
              anchor.bookId != catalog.book.id ||
              anchor.deletedAt != null)) {
        return null;
      }
      if (request.mode == EditorMode.refund &&
          anchor!.plan.kind != TransactionKind.expense) {
        return null;
      }

      final originalId = request.mode == EditorMode.refund
          ? anchor!.id
          : anchor?.plan.originalId;
      final available = originalId == null
          ? const <String, int>{}
          : await actions.repository.refundCapacity(
              originalId,
              excluding: request.mode == EditorMode.edit ? anchor!.id : null,
            );
      final key = (
        bookId: catalog.book.id,
        scope: request.id == null
            ? 'new'
            : '${request.mode.name}:${request.id}',
      );
      final saved = await persistence.read(key);
      if (!ref.mounted) return null;
      final editor = EntryEditor(
        catalog: catalog,
        mode: request.mode,
        anchor: anchor,
        available: available,
        key: key,
        actions: actions,
        persistence: persistence,
        saved: saved == null ? null : EntryInput.decode(saved),
      );
      ref.onDispose(editor.dispose);
      return editor;
    });

final class DraftPersistence {
  DraftPersistence(this.repository);
  final DriftLedgerRepository repository;
  final _pending = <EditorKey, Future<void>>{};

  Future<void> write(EditorKey key, String value) => _schedule(
    key,
    () => repository.writeEntryDraft(key.bookId, key.scope, value),
  );

  Future<void> clear(EditorKey key) =>
      _schedule(key, () => repository.clearEntryDraft(key.bookId, key.scope));

  Future<String?> read(EditorKey key) async {
    await flush(key);
    return repository.readEntryDraft(key.bookId, key.scope);
  }

  Future<void> flush(EditorKey key) async {
    var operation = _pending[key];
    while (operation != null) {
      await operation;
      operation = _pending[key];
    }
  }

  Future<void> _schedule(EditorKey key, Future<void> Function() action) {
    final previous = _pending[key];
    late final Future<void> queued;
    queued = (previous ?? Future<void>.value())
        .then((_) => action(), onError: (Object _, StackTrace _) => action())
        .whenComplete(() {
          if (identical(_pending[key], queued)) _pending.remove(key);
        });
    _pending[key] = queued;
    return queued;
  }
}

final class EntryInput {
  const EntryInput({
    required this.attempt,
    required this.kind,
    required this.date,
    this.version,
    this.amount = '0',
    this.accountId = '',
    this.categoryId = '',
    this.targetId = '',
    this.targetAmount = '',
    this.rate = '',
    this.targetRate = '',
    this.note = '',
  });

  factory EntryInput.decode(String source) {
    final values = jsonDecode(source) as Map<String, dynamic>;
    if (values['schema'] != 1) {
      throw const FormatException('Unsupported draft schema');
    }
    return EntryInput(
      attempt: values['attempt'] as String,
      kind: TransactionKind.values.byName(values['kind'] as String),
      date: DateTime.fromMillisecondsSinceEpoch(
        values['date'] as int,
        isUtc: true,
      ),
      version: values['version'] as String?,
      amount: values['amount'] as String,
      accountId: values['account'] as String,
      categoryId: values['category'] as String,
      targetId: values['target'] as String,
      targetAmount: values['targetAmount'] as String,
      rate: values['rate'] as String,
      targetRate: values['targetRate'] as String,
      note: values['note'] as String,
    );
  }

  final String attempt;
  final TransactionKind kind;
  final DateTime date;
  final String? version;
  final String amount;
  final String accountId;
  final String categoryId;
  final String targetId;
  final String targetAmount;
  final String rate;
  final String targetRate;
  final String note;

  EntryInput copyWith({
    TransactionKind? kind,
    DateTime? date,
    String? amount,
    String? accountId,
    String? categoryId,
    String? targetId,
    String? targetAmount,
    String? rate,
    String? targetRate,
    String? note,
  }) => EntryInput(
    attempt: attempt,
    version: version,
    kind: kind ?? this.kind,
    date: date ?? this.date,
    amount: amount ?? this.amount,
    accountId: accountId ?? this.accountId,
    categoryId: categoryId ?? this.categoryId,
    targetId: targetId ?? this.targetId,
    targetAmount: targetAmount ?? this.targetAmount,
    rate: rate ?? this.rate,
    targetRate: targetRate ?? this.targetRate,
    note: note ?? this.note,
  );

  String encode() => jsonEncode({
    'schema': 1,
    'attempt': attempt,
    'kind': kind.name,
    'date': date.millisecondsSinceEpoch,
    'version': version,
    'amount': amount,
    'account': accountId,
    'category': categoryId,
    'target': targetId,
    'targetAmount': targetAmount,
    'rate': rate,
    'targetRate': targetRate,
    'note': note,
  });
}

final class EntryEditor extends ChangeNotifier {
  EntryEditor({
    required this.catalog,
    required this.mode,
    required this.anchor,
    required this.available,
    required this.key,
    required this.actions,
    required this.persistence,
    required EntryInput? saved,
  }) {
    input = saved ?? _fresh();
    hasDraft = saved != null;
    restored = saved != null;
  }

  final LedgerCatalog catalog;
  final EditorMode mode;
  final LedgerTransaction? anchor;
  final Map<String, int> available;
  final EditorKey key;
  final EntryActions actions;
  final DraftPersistence persistence;

  late EntryInput input;
  bool hasDraft = false;
  bool restored = false;
  bool busy = false;
  bool hasSaved = false;
  Object? error;
  bool draftError = false;
  bool _disposed = false;

  bool get stale => mode == EditorMode.edit && input.version != anchor!.version;
  bool get fixedAmounts =>
      mode == EditorMode.edit &&
      (anchor!.plan.allocations.length > 1 ||
          input.kind == TransactionKind.opening ||
          input.kind == TransactionKind.adjustment);
  Account? get account => _account(input.accountId);
  Account? get target => _account(input.targetId);
  Currency get currency => account?.currency ?? catalog.book.currency;
  bool get transfer => input.kind == TransactionKind.transfer;
  bool get refund => input.kind == TransactionKind.refund;
  bool get mixedTransfer =>
      transfer && target != null && target!.currency != currency;
  String? get originalId =>
      mode == EditorMode.refund ? anchor!.id : anchor?.plan.originalId;
  bool get canContinue => mode == EditorMode.create;
  bool get needsRate => !refund && currency != catalog.book.currency;
  bool get needsTargetRate =>
      mixedTransfer && target!.currency != catalog.book.currency;

  List<Category> get categories => catalog.categories.values.where((item) {
    if (refund) {
      return available.containsKey(item.id) &&
          ((available[item.id] ?? 0) > 0 || item.id == input.categoryId);
    }
    return item.kind ==
        (input.kind == TransactionKind.income
            ? CategoryKind.income
            : CategoryKind.expense);
  }).toList();

  Money? get calculated {
    try {
      return evaluateAmount(currency, input.amount);
    } on FormatException {
      return null;
    } on RangeError {
      return null;
    }
  }

  void setKind(TransactionKind kind) {
    if (mode != EditorMode.create || input.kind == kind) return;
    final other = _otherAccount(input.accountId);
    update(
      input.copyWith(
        kind: kind,
        categoryId: _defaultCategory(kind),
        targetId: other,
        targetAmount: '',
        targetRate: '',
      ),
    );
  }

  void selectAccount(Account value, {bool receiving = false}) {
    if (receiving) {
      update(
        input.copyWith(targetId: value.id, targetAmount: '', targetRate: ''),
      );
    } else {
      update(
        input.copyWith(
          accountId: value.id,
          rate: '',
          targetId: value.id == input.targetId
              ? _otherAccount(value.id)
              : input.targetId,
          targetAmount: '',
          targetRate: '',
        ),
      );
    }
  }

  void pressKey(String keyValue) {
    final before = input.amount;
    if (keyValue == 'delete') {
      if (before.length < 2) {
        update(input.copyWith(amount: '0'));
      } else {
        update(input.copyWith(amount: before.substring(0, before.length - 1)));
      }
      return;
    }
    if (before.length >= 80) return;
    final operator = RegExp('[+−×÷]');
    final currentNumber = before.split(operator).last;
    if (keyValue == '.') {
      if (currentNumber.contains('.')) return;
      update(
        input.copyWith(amount: before + (currentNumber.isEmpty ? '0.' : '.')),
      );
    } else if (operator.hasMatch(keyValue)) {
      if (before.endsWith('.')) return;
      final prefix = currentNumber.isEmpty
          ? before.substring(0, before.length - 1)
          : before;
      update(input.copyWith(amount: prefix + keyValue));
    } else {
      final prefix = currentNumber == '0'
          ? before.substring(0, before.length - 1)
          : before;
      update(input.copyWith(amount: prefix + keyValue));
    }
  }

  void update(EntryInput value) {
    if (busy || stale) return;
    input = value;
    error = null;
    hasDraft = true;
    notifyListeners();
    unawaited(_persist(value));
  }

  Future<void> _persist(EntryInput value) async {
    try {
      await persistence.write(key, value.encode());
      if (identical(input, value) && draftError) {
        draftError = false;
        _notify();
      }
    } catch (_) {
      if (identical(input, value)) {
        draftError = true;
        _notify();
      }
    }
  }

  Future<void> clear() async {
    if (busy) return;
    busy = true;
    _notify();
    try {
      await persistence.clear(key);
      input = _fresh();
      hasDraft = restored = draftError = false;
      error = null;
    } catch (failure) {
      error = failure;
    } finally {
      busy = false;
      _notify();
    }
  }

  Future<bool> submit({required bool continuous}) async {
    if (busy || stale) return false;
    busy = true;
    error = null;
    _notify();
    try {
      final draft = _buildDraft();
      await persistence.flush(key);
      await actions.repository.commitEntryDraft(
        bookId: catalog.book.id,
        scope: key.scope,
        draft: draft,
        occurredAt: input.date,
        attemptId: input.attempt,
        memo: input.note.trim().isEmpty ? null : input.note.trim(),
        existingId: mode == EditorMode.edit ? anchor!.id : null,
        expectedVersion: input.version,
      );
      actions.changed();
      hasSaved = true;
      hasDraft = restored = draftError = false;
      if (continuous) {
        input = EntryInput(
          attempt: const Uuid().v4(),
          kind: input.kind,
          date: DateTime.now(),
          accountId: input.accountId,
          categoryId: input.categoryId,
          targetId: input.targetId,
          rate: input.rate,
          targetRate: input.targetRate,
        );
      }
      return true;
    } catch (failure) {
      error = failure;
      return false;
    } finally {
      busy = false;
      _notify();
    }
  }

  LedgerDraft _buildDraft() {
    final first = account;
    if (first == null) throw const EditorInputException(EditorIssue.selection);
    if (fixedAmounts) {
      final posting = anchor!.plan.postings.first;
      if (input.kind == TransactionKind.opening ||
          input.kind == TransactionKind.adjustment) {
        final displayed = first.kind == AccountKind.liability
            ? -posting.minor
            : posting.minor;
        final value = AccountAmount(
          first.id,
          Money(first.currency, displayed),
          rate: posting.rate,
        );
        return input.kind == TransactionKind.opening
            ? BalanceEntry.opening(value)
            : BalanceEntry.adjustment(value);
      }
    }
    final Money amount;
    final List<Allocation> splits;
    if (fixedAmounts) {
      amount = Money(currency, anchor!.plan.postings.first.minor.abs());
      splits = [
        for (final split in anchor!.plan.allocations)
          (categoryId: split.categoryId, minor: split.minor),
      ];
    } else {
      amount =
          calculated ?? (throw const EditorInputException(EditorIssue.amount));
      if (amount.minor <= 0) {
        throw const EditorInputException(EditorIssue.amount);
      }
      splits = [(categoryId: input.categoryId, minor: amount.minor)];
      if (!transfer &&
          !categories.any((category) => category.id == input.categoryId)) {
        throw const EditorInputException(EditorIssue.selection);
      }
    }
    if (refund) return Refund(originalId!, splits);

    final ExchangeRate? rate = fixedAmounts
        ? anchor!.plan.postings.first.rate
        : _quote(input.rate, needsRate);
    final leg = AccountAmount(first.id, amount, rate: rate);
    if (!transfer) {
      return input.kind == TransactionKind.income
          ? CashFlow.income(leg, splits)
          : CashFlow.expense(leg, splits);
    }
    final second = target;
    if (second == null || first.id == second.id) {
      throw const EditorInputException(EditorIssue.selection);
    }
    final received = mixedTransfer
        ? _parsePositive(second.currency, input.targetAmount)
        : amount;
    return Transfer(
      from: leg,
      to: AccountAmount(
        second.id,
        received,
        rate: mixedTransfer ? _quote(input.targetRate, needsTargetRate) : rate,
      ),
    );
  }

  EntryInput _fresh() {
    final attempt = const Uuid().v4();
    if (mode == EditorMode.create) {
      final id = catalog.accounts.firstOrNull?.id ?? '';
      return EntryInput(
        attempt: attempt,
        kind: TransactionKind.expense,
        date: DateTime.now(),
        accountId: id,
        categoryId: _defaultCategory(TransactionKind.expense),
        targetId: _otherAccount(id),
      );
    }
    final entry = anchor!;
    final first = entry.plan.postings.first;
    if (mode == EditorMode.refund) {
      return EntryInput(
        attempt: attempt,
        kind: TransactionKind.refund,
        date: DateTime.now(),
        accountId: first.accountId!,
        categoryId:
            available.entries
                .where((item) => item.value > 0)
                .firstOrNull
                ?.key ??
            '',
      );
    }
    final second = entry.plan.kind == TransactionKind.transfer
        ? entry.plan.postings[1]
        : null;
    return EntryInput(
      attempt: attempt,
      version: entry.version,
      kind: entry.plan.kind,
      date: entry.occurredAt,
      accountId: first.accountId ?? '',
      categoryId: entry.plan.allocations.firstOrNull?.categoryId ?? '',
      amount: Money(first.currency, first.minor.abs()).toDecimal(),
      rate: _rateText(first.rate),
      targetId: second?.accountId ?? '',
      targetAmount: second == null
          ? ''
          : Money(second.currency, second.minor.abs()).toDecimal(),
      targetRate: _rateText(second?.rate),
      note: entry.memo ?? '',
    );
  }

  Account? _account(String id) =>
      catalog.accounts.where((item) => item.id == id).firstOrNull;

  String _otherAccount(String id) =>
      catalog.accounts.where((item) => item.id != id).firstOrNull?.id ?? '';

  String _defaultCategory(TransactionKind kind) =>
      catalog.categories.values
          .where(
            (item) =>
                item.kind ==
                (kind == TransactionKind.income
                    ? CategoryKind.income
                    : CategoryKind.expense),
          )
          .firstOrNull
          ?.id ??
      '';

  static String _rateText(ExchangeRate? rate) =>
      rate == null ? '' : '${rate.numerator}/${rate.denominator}';

  static Money _parsePositive(Currency currency, String value) {
    try {
      final money = Money.parse(currency, value.trim());
      if (money.minor > 0) return money;
    } on FormatException {
      // Translate parsing errors to the editor's validation.
    } on RangeError {
      // Translate amounts beyond SQLite's exact integer range.
    }
    throw const EditorInputException(EditorIssue.amount);
  }

  static ExchangeRate? _quote(String input, bool required) {
    if (!required) return null;
    final value = input.trim();
    try {
      if (value.length <= 80) {
        final parts = value.split('/');
        if (parts.length == 2 &&
            parts.every((part) => RegExp(r'^\d+$').hasMatch(part))) {
          return ExchangeRate(BigInt.parse(parts[0]), BigInt.parse(parts[1]));
        }
        return ExchangeRate.parse(value);
      }
    } on FormatException {
      // Report a readable, localized validation message.
    } on ArgumentError {
      // Zero rates are invalid.
    }
    throw const EditorInputException(EditorIssue.rate);
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
