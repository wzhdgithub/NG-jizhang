import 'package:accounting/core/money/money.dart';
import 'package:accounting/features/ledger/application/entry_editor.dart';
import 'package:accounting/features/ledger/domain/ledger.dart';
import 'package:accounting/l10n/generated/app_localizations.dart';
import 'package:intl/intl.dart';
import 'package:flutter/widgets.dart';
import 'package:accounting/features/security/presentation/privacy_scope.dart';

String visibleLedgerMoney(
  BuildContext context,
  Currency currency,
  BigInt minor,
  String locale, {
  bool positiveSign = false,
}) => AmountPrivacy.hides(context)
    ? '••••'
    : ledgerMoney(currency, minor, locale, positiveSign: positiveSign);

String ledgerMoney(
  Currency currency,
  BigInt minor,
  String locale, {
  bool positiveSign = false,
}) {
  final symbols = NumberFormat.decimalPattern(locale).symbols;
  final absolute = minor.abs();
  final digits = (absolute ~/ currency.factor).toString();
  final whole = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i != 0 && (digits.length - i) % 3 == 0) whole.write(symbols.GROUP_SEP);
    whole.write(digits[i]);
  }
  final fraction = (absolute % currency.factor).toString().padLeft(
    currency.scale,
    '0',
  );
  final sign = minor.isNegative
      ? '−'
      : positiveSign && minor != BigInt.zero
      ? '+'
      : '';
  final decimals = currency.scale == 0 ? '' : '${symbols.DECIMAL_SEP}$fraction';
  return '$sign${currency.code == 'CNY' ? '¥' : '${currency.code} '}$whole$decimals';
}

String ledgerDate(DateTime value) {
  final iso = value.toLocal().toIso8601String();
  return iso.substring(0, iso.indexOf('T') + 6).replaceFirst('T', ' ');
}

DateTime parseLedgerDate(String value) {
  final text = value.trim();
  final parsed = DateTime.tryParse(text);
  if (parsed == null || ledgerDate(parsed) != text) {
    throw const FormatException('Expected a local date and time');
  }
  return parsed;
}

int entryDisplayMinor(TransactionKind kind, int minor) => switch (kind) {
  TransactionKind.expense => -minor.abs(),
  TransactionKind.transfer => minor.abs(),
  _ => minor,
};

String ledgerDay(DateTime value) => ledgerDate(value).split(' ').first;

String ledgerTime(DateTime value) => ledgerDate(value).split(' ').last;

String ledgerKind(AppLocalizations strings, TransactionKind kind) =>
    switch (kind) {
      TransactionKind.expense => strings.expense,
      TransactionKind.income => strings.income,
      TransactionKind.transfer => strings.transfer,
      TransactionKind.refund => strings.refund,
      TransactionKind.opening => strings.opening,
      TransactionKind.adjustment => strings.adjustment,
    };

String ledgerProblem(AppLocalizations strings, Object error) => switch (error) {
  EditorInputException(issue: EditorIssue.amount) => strings.entryAmountError,
  EditorInputException(issue: EditorIssue.selection) => strings.entrySetupError,
  EditorInputException(issue: EditorIssue.rate) => strings.entryRateError,
  LedgerException(
    code: LedgerError.staleVersion ||
        LedgerError.deletedTransaction ||
        LedgerError.activeTransaction,
  ) =>
    strings.entryConflictError,
  LedgerException(code: LedgerError.invalidSplits) => strings.splitTotalHint,
  LedgerException(code: LedgerError.activeRefunds) =>
    strings.entryProtectedError,
  LedgerException(code: LedgerError.invalidRefund || LedgerError.refundLimit) =>
    strings.entryRefundError,
  LedgerException(code: LedgerError.invalidAmount) ||
  RangeError() => strings.entryAmountError,
  LedgerException(code: LedgerError.missingRate || LedgerError.invalidRate) =>
    strings.entryRateError,
  LedgerException(
    code: LedgerError.invalidCategory ||
        LedgerError.invalidTransfer ||
        LedgerError.wrongCurrency,
  ) =>
    strings.entrySetupError,
  _ => strings.entryFailure,
};
