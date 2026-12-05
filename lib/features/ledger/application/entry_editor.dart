import 'dart:async';
import 'dart:convert';

import 'package:accounting/app/theme/visual_settings.dart';
import 'package:accounting/core/money/amount_expression.dart';
import 'package:accounting/core/money/money.dart';
import 'package:accounting/features/auto_entry/application/android_features.dart';
import 'package:accounting/features/auto_entry/domain/capture_candidate.dart';
import 'package:accounting/features/auto_entry/data/capture_inbox.dart';
import 'package:accounting/features/ledger/application/ledger_view_models.dart';
import 'package:accounting/features/ledger/application/management_view_models.dart';
import 'package:accounting/features/ledger/data/drift_ledger_repository.dart';
import 'package:accounting/features/ledger/domain/ledger.dart';
import 'package:accounting/features/ledger/domain/ledger_extensions.dart';
import 'package:accounting/features/ledger/domain/ledger_management.dart'
    show WalletType;
import 'package:flutter/foundation.dart' show ChangeNotifier;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

enum EditorMode { create, edit, copy, refund, capture }

extension LedgerEntryEditing on LedgerTransaction {
  bool get canEditEntry =>
      deletedAt == null &&
      plan.kind != TransactionKind.opening &&
      plan.kind != TransactionKind.adjustment &&
      source?.type != 'reimbursement';

  bool get canCopyEntry => canEditEntry && plan.kind != TransactionKind.refund;

  bool get canChangeCategory =>
      canCopyEntry &&
      (plan.kind == TransactionKind.expense ||
          plan.kind == TransactionKind.income) &&
      plan.allocations.length == 1;
}

enum EditorIssue { amount, selection, rate }

final class EditorInputException implements Exception {
  const EditorInputException(this.issue);
  final EditorIssue issue;
}

typedef EditorRequest = ({
  EditorMode mode,
  String? id,
  String language,
  String? from,
  String? to,
  String? book,
  TransactionKind? initialKind,
});
typedef EditorKey = ({String bookId, String scope});

final draftPersistenceProvider = Provider<DraftPersistence>(
  (ref) => DraftPersistence(ref.watch(entryActionsProvider).repository),
);

final editorProvider = FutureProvider.autoDispose
    .family<EntryEditor?, EditorRequest>((ref, request) async {
      final actions = ref.watch(entryActionsProvider);
      final persistence = ref.watch(draftPersistenceProvider);
      final capture = request.mode == EditorMode.capture;
      final suggestion = capture && request.id != null
          ? await ref.watch(captureInboxProvider).pending(request.id!)
          : null;
      if (capture && suggestion == null) return null;
      final captureHints = suggestion == null
          ? null
          : await ref.read(captureInboxProvider).hints(suggestion.fingerprint);
      final original = capture && suggestion?.kind == TransactionKind.refund
          ? request.from
          : null;
      final anchorId = capture ? original : request.id;
      final anchor = anchorId == null
          ? null
          : await actions.repository.find(anchorId);
      if (suggestion?.kind == TransactionKind.refund &&
          (anchor?.plan.kind != TransactionKind.expense ||
              anchor?.deletedAt != null ||
              anchor?.plan.postings.first.currency != captureCurrency)) {
        return null;
      }
      if (!capture &&
          request.mode != EditorMode.create &&
          (anchor == null || anchor.deletedAt != null)) {
        return null;
      }
      if (request.mode == EditorMode.refund &&
          anchor!.plan.kind != TransactionKind.expense) {
        return null;
      }
      if (request.mode == EditorMode.copy && !anchor!.canCopyEntry) return null;

      if (!ref.mounted) return null;
      final book = anchor?.bookId ?? request.book;
      final catalog = await ref.watch(
        book == null
            ? ledgerCatalogProvider(request.language).future
            : catalogForBookProvider(book).future,
      );

      final originalId = request.mode == EditorMode.refund
          ? anchor!.id
          : original ?? anchor?.plan.originalId;
      final available = originalId == null
          ? const <String, int>{}
          : await actions.repository.refundCapacity(
              originalId,
              excluding: request.mode == EditorMode.edit ? anchor!.id : null,
            );
      final key = (
        bookId: catalog.book.id,
        scope: request.id != null
            ? '${request.mode.name}:${request.id}'
            : request.from != null || request.to != null
            ? 'transfer:${request.from ?? ''}:${request.to ?? ''}'
            : request.initialKind == null
            ? 'new'
            : 'new:${request.initialKind!.name}',
      );
      final correction = suggestion?.source == CaptureSource.ocr
          ? await ref
                .read(captureInboxProvider)
                .correction(
                  catalog.book.id,
                  captureHints?.merchant,
                  suggestion?.kind,
                  captureHints?.account,
                )
          : null;
      final saved = await persistence.read(key);
      if (!ref.mounted) return null;
      final preferred = ref
          .read(visualSettingsProvider)
          .accounts[catalog.book.id];
      final editor = EntryEditor(
        catalog: catalog,
        mode: request.mode,
        anchor: anchor,
        available: available,
        key: key,
        actions: actions,
        persistence: persistence,
        saved: saved == null ? null : EntryInput.decode(saved),
        transferFrom: request.from,
        transferTo: request.to,
        initialKind: request.initialKind,
        suggestion: suggestion,
        captureHints: captureHints,
        correction: correction,
        defaultAccountId: preferred,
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
    this.refundOriginal,
    this.amount = '0',
    this.accountId = '',
    this.categoryId = '',
    this.targetId = '',
    this.targetAmount = '',
    this.rate = '',
    this.targetRate = '',
    this.note = '',
    this.splits,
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
      refundOriginal: values['refundOriginal'] as String?,
      amount: values['amount'] as String,
      accountId: values['account'] as String,
      categoryId: values['category'] as String,
      targetId: values['target'] as String,
      targetAmount: values['targetAmount'] as String,
      rate: values['rate'] as String,
      targetRate: values['targetRate'] as String,
      note: values['note'] as String,
      splits: (values['splits'] as List<dynamic>?)?.map((row) {
        final item = row as List<dynamic>;
        return (categoryId: item[0] as String, minor: item[1] as int);
      }).toList(),
    );
  }

  final String attempt;
  final TransactionKind kind;
  final DateTime date;
  final String? version;
  final String? refundOriginal;
  final String amount;
  final String accountId;
  final String categoryId;
  final String targetId;
  final String targetAmount;
  final String rate;
  final String targetRate;
  final String note;
  final List<Allocation>? splits;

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
    List<Allocation>? splits,
  }) => EntryInput(
    attempt: attempt,
    version: version,
    refundOriginal: refundOriginal,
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
    splits: splits ?? this.splits,
  );

  String encode() => jsonEncode({
    'schema': 1,
    'attempt': attempt,
    'kind': kind.name,
    'date': date.millisecondsSinceEpoch,
    'version': version,
    if (refundOriginal != null) 'refundOriginal': refundOriginal,
    'amount': amount,
    'account': accountId,
    'category': categoryId,
    'target': targetId,
    'targetAmount': targetAmount,
    'rate': rate,
    'targetRate': targetRate,
    'note': note,
    if (splits case final lines?)
      'splits': [
        for (final line in lines) [line.categoryId, line.minor],
      ],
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
    this.transferFrom,
    this.transferTo,
    this.initialKind,
    this.suggestion,
    this.captureHints,
    this.correction,
    this.defaultAccountId,
  }) {
    final compatible =
        saved != null &&
        (suggestion?.kind != TransactionKind.refund ||
            saved.refundOriginal == anchor?.id);
    input = compatible ? saved : _fresh();
    hasDraft = restored = compatible;
  }

  final LedgerCatalog catalog;
  final EditorMode mode;
  final LedgerTransaction? anchor;
  final Map<String, int> available;
  final EditorKey key;
  final EntryActions actions;
  final DraftPersistence persistence;
  final String? transferFrom;
  final String? transferTo;
  final TransactionKind? initialKind;
  final CaptureCandidate? suggestion;
  final CaptureHints? captureHints;
  final ({String? categoryId, String? accountId})? correction;
  final String? defaultAccountId;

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
      ((refund && anchor!.plan.allocations.length > 1) ||
          input.kind == TransactionKind.opening ||
          input.kind == TransactionKind.adjustment);
  Account? get account => _account(input.accountId);
  Account? get target => _account(input.targetId);
  Currency get currency => account?.currency ?? catalog.book.currency;
  bool get transfer => input.kind == TransactionKind.transfer;
  bool get refund => input.kind == TransactionKind.refund;
  bool get mixedTransfer =>
      transfer && target != null && target!.currency != currency;
  bool get canSwapTransferAccounts =>
      transfer &&
      account != null &&
      target != null &&
      input.accountId != input.targetId &&
      catalog.walletProfiles[input.accountId]?.archived != true &&
      catalog.walletProfiles[input.targetId]?.archived != true &&
      (!mixedTransfer || calculated != null);
  String? get originalId =>
      mode == EditorMode.refund || (mode == EditorMode.capture && refund)
      ? anchor!.id
      : anchor?.plan.originalId;
  bool get canContinue => mode == EditorMode.create;
  bool get choosesKind =>
      canContinue || (mode == EditorMode.capture && !refund);
  bool get choosesTransfer =>
      canContinue || suggestion?.source == CaptureSource.ocr;
  bool get canSplit =>
      input.kind == TransactionKind.expense ||
      input.kind == TransactionKind.income;
  List<Allocation> get splits =>
      input.splits ??
      [
        if ((mode == EditorMode.edit || mode == EditorMode.copy) &&
            canSplit &&
            anchor!.plan.allocations.length > 1)
          for (final split in anchor!.plan.allocations)
            (categoryId: split.categoryId, minor: split.minor),
      ];
  bool get needsRate => !refund && currency != catalog.book.currency;
  bool get needsTargetRate =>
      mixedTransfer && target!.currency != catalog.book.currency;

  List<Account> get selectableAccounts => catalog.accounts
      .where(
        (item) =>
            catalog.walletProfiles[item.id]?.archived != true &&
            (mode != EditorMode.capture || item.currency == captureCurrency),
      )
      .toList();

  bool _selectableCategory(String id) {
    final item = catalog.categoryProfiles[id];
    if (item == null) return true;
    final parent = catalog.categoryProfiles[item.parentId];
    return !item.hidden &&
        !item.archived &&
        parent?.hidden != true &&
        parent?.archived != true;
  }

  List<Category> get categories => catalog.categories.values.where((item) {
    if (refund) {
      return available.containsKey(item.id) &&
          ((available[item.id] ?? 0) > 0 || item.id == input.categoryId);
    }
    return (_selectableCategory(item.id) ||
            anchor?.plan.allocations.any(
                  (split) => split.categoryId == item.id,
                ) ==
                true) &&
        item.kind ==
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
    if (!choosesKind ||
        input.kind == kind ||
        (kind == TransactionKind.transfer && !choosesTransfer)) {
      return;
    }
    final other = _otherAccount(input.accountId);
    update(
      input.copyWith(
        kind: kind,
        splits: const [],
        categoryId: _defaultCategory(kind),
        targetId: mode == EditorMode.capture ? '' : other,
        targetAmount: '',
        targetRate: _rateText(catalog.walletProfiles[other]?.valuationRate),
      ),
    );
  }

  void selectAccount(Account value, {bool receiving = false}) {
    if (!receiving && splits.isNotEmpty && value.currency != currency) return;
    if (receiving) {
      if (value.id == input.targetId) return;
      update(
        input.copyWith(
          targetId: value.id,
          targetAmount: '',
          targetRate: _rateText(
            catalog.walletProfiles[value.id]?.valuationRate,
          ),
        ),
      );
    } else {
      if (value.id == input.accountId) return;
      final targetChanges = value.id == input.targetId;
      final destination = targetChanges
          ? (mode == EditorMode.capture ? '' : _otherAccount(value.id))
          : input.targetId;
      final keepReceived =
          !targetChanges && mixedTransfer && value.currency != target!.currency;
      update(
        input.copyWith(
          accountId: value.id,
          rate: _rateText(catalog.walletProfiles[value.id]?.valuationRate),
          targetId: destination,
          targetAmount: keepReceived ? input.targetAmount : '',
          targetRate: targetChanges
              ? _rateText(catalog.walletProfiles[destination]?.valuationRate)
              : input.targetRate,
        ),
      );
    }
  }

  void swapTransferAccounts() {
    if (!canSwapTransferAccounts) return;
    final received = mixedTransfer ? calculated!.toDecimal() : '';
    update(
      input.copyWith(
        accountId: input.targetId,
        targetId: input.accountId,
        amount: mixedTransfer
            ? input.targetAmount.trim().isEmpty
                  ? '0'
                  : input.targetAmount.trim()
            : input.amount,
        targetAmount: received,
        rate: mixedTransfer ? input.targetRate : input.rate,
        targetRate: mixedTransfer ? input.rate : input.targetRate,
      ),
    );
  }

  void applyTemplate(EntryBlueprint entry) {
    if (mode != EditorMode.create) return;
    final wallet = _account(entry.account.accountId);
    if (wallet == null ||
        catalog.walletProfiles[wallet.id]?.archived == true ||
        wallet.currency != entry.account.amount.currency ||
        entry.allocations.any(
          (value) =>
              !_selectableCategory(value.categoryId) ||
              !catalog.categories.containsKey(value.categoryId),
        )) {
      throw const EditorInputException(EditorIssue.selection);
    }
    update(
      input.copyWith(
        kind: entry.kind,
        accountId: wallet.id,
        amount: entry.account.amount.toDecimal(),
        categoryId: entry.allocations.first.categoryId,
        rate: _rateText(entry.account.rate),
        note: entry.memo ?? '',
        splits: entry.allocations.length > 1 ? entry.allocations : const [],
      ),
    );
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
        captureKey: suggestion?.fingerprint,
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
    if (first == null ||
        ((choosesKind ||
                mode == EditorMode.capture ||
                mode == EditorMode.copy) &&
            catalog.walletProfiles[first.id]?.archived == true)) {
      throw const EditorInputException(EditorIssue.selection);
    }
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
      splits = canSplit && this.splits.isNotEmpty
          ? this.splits
          : [(categoryId: input.categoryId, minor: amount.minor)];
      if (!transfer) {
        final allowed = categories.map((category) => category.id).toSet();
        if (splits.any((split) => !allowed.contains(split.categoryId))) {
          throw const EditorInputException(EditorIssue.selection);
        }
      }
    }
    if (refund) {
      return Refund(
        originalId!,
        splits,
        receivingAccountId: mode == EditorMode.capture ? input.accountId : null,
      );
    }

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
    if (second == null ||
        first.id == second.id ||
        ((choosesKind || mode == EditorMode.copy) &&
            catalog.walletProfiles[second.id]?.archived == true)) {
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
    if (suggestion case final item?) {
      final walletType = switch (item.source) {
        CaptureSource.wechat => WalletType.wechat,
        CaptureSource.alipay => WalletType.alipay,
        CaptureSource.ocr => null,
      };
      final preferred = selectableAccounts
          .where(
            (account) => catalog.walletProfiles[account.id]?.type == walletType,
          )
          .firstOrNull;
      final matchingAccount = selectableAccounts
          .where((account) => account.name == captureHints?.account)
          .singleOrNull;
      final remembered = selectableAccounts
          .where((account) => account.id == correction?.accountId)
          .singleOrNull;
      final selected = item.source == CaptureSource.ocr
          ? (remembered ?? matchingAccount)?.id ?? ''
          : (preferred ?? selectableAccounts.firstOrNull)?.id ?? '';
      final target =
          selectableAccounts
              .where(
                (account) =>
                    account.id != selected &&
                    account.name == captureHints?.target,
              )
              .singleOrNull
              ?.id ??
          '';
      final kind = item.kind ?? TransactionKind.expense;
      final rememberedCategory = catalog.categories[correction?.categoryId];
      final category = kind == TransactionKind.refund
          ? available.entries
                    .where((entry) => entry.value > 0)
                    .firstOrNull
                    ?.key ??
                ''
          : rememberedCategory != null &&
                _selectableCategory(rememberedCategory.id) &&
                rememberedCategory.kind ==
                    (kind == TransactionKind.income
                        ? CategoryKind.income
                        : CategoryKind.expense)
          ? rememberedCategory.id
          : _defaultCategory(kind);
      final date = item.capturedAt;
      final clock = captureHints?.clock?.split(':');
      final proposed = clock == null
          ? date
          : DateTime(
              date.year,
              date.month,
              date.day,
              int.parse(clock[0]),
              int.parse(clock[1]),
            );
      return EntryInput(
        attempt: attempt,
        kind: kind,
        refundOriginal: kind == TransactionKind.refund ? anchor?.id : null,
        date: item.occurredAt ?? proposed,
        accountId: selected,
        note: [
          captureHints?.merchant,
          captureHints?.note,
        ].whereType<String>().toSet().join(' · '),
        categoryId: category,
        targetId: target,
        targetRate: _rateText(catalog.walletProfiles[target]?.valuationRate),
        amount: item.minor == null
            ? ''
            : Money(captureCurrency, item.minor!).toDecimal(),
        rate: _rateText(catalog.walletProfiles[selected]?.valuationRate),
      );
    }
    if (mode == EditorMode.create) {
      final shortcut = transferFrom != null || transferTo != null;
      final incoming = selectableAccounts
          .where((item) => item.id == transferTo)
          .firstOrNull
          ?.id;
      final outgoing = selectableAccounts
          .where((item) => item.id == transferFrom)
          .firstOrNull
          ?.id;
      final preferred = selectableAccounts
          .where((item) => item.id == defaultAccountId && item.id != incoming)
          .firstOrNull
          ?.id;
      final id = outgoing ?? preferred ?? _otherAccount(incoming ?? '');
      final targetId = incoming ?? _otherAccount(id);
      final kind = shortcut
          ? TransactionKind.transfer
          : initialKind ?? TransactionKind.expense;
      return EntryInput(
        attempt: attempt,
        kind: kind,
        date: DateTime.now(),
        accountId: id,
        categoryId: _defaultCategory(kind),
        targetId: targetId,
        rate: _rateText(catalog.walletProfiles[id]?.valuationRate),
        targetRate: _rateText(catalog.walletProfiles[targetId]?.valuationRate),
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
      version: mode == EditorMode.edit ? entry.version : null,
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
      selectableAccounts.where((item) => item.id != id).firstOrNull?.id ?? '';

  String _defaultCategory(TransactionKind kind) =>
      catalog.categories.values
          .where(
            (item) =>
                _selectableCategory(item.id) &&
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
