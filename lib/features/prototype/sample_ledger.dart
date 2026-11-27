import 'package:accounting/design_system/ledger_glyphs.dart';
import 'package:accounting/l10n/generated/app_localizations.dart';
import 'package:intl/intl.dart';
import 'package:prism_ui/icons/glyph.dart';

enum SampleCategory {
  food,
  transport,
  shopping,
  salary;

  String label(AppLocalizations strings) => switch (this) {
    food => strings.food,
    transport => strings.transport,
    shopping => strings.shopping,
    salary => strings.salary,
  };

  Glyph get glyph => switch (this) {
    food => LedgerGlyphs.coffee,
    transport => LedgerGlyphs.transit,
    shopping => LedgerGlyphs.bag,
    salary => LedgerGlyphs.income,
  };
}

enum SampleAccount {
  bank,
  wechat,
  alipay,
  cash,
  creditCard;

  String label(AppLocalizations strings) => switch (this) {
    bank => strings.bank,
    wechat => strings.wechat,
    alipay => strings.alipay,
    cash => strings.cash,
    creditCard => strings.creditCard,
  };

  int get balance => switch (this) {
    bank => 2246832,
    wechat => 147520,
    alipay => 88000,
    cash => 24000,
    creditCard => -102260,
  };
}

enum SampleEntry {
  coffee(27, '09:18', -2800, SampleCategory.food, SampleAccount.wechat),
  lunch(27, '12:16', -3850, SampleCategory.food, SampleAccount.alipay),
  transport(27, '08:37', -500, SampleCategory.transport, SampleAccount.alipay),
  groceries(26, '18:42', -12680, SampleCategory.shopping, SampleAccount.wechat),
  salary(26, '10:00', 868000, SampleCategory.salary, SampleAccount.bank);

  const SampleEntry(
    this.day,
    this.time,
    this.cents,
    this.category,
    this.account,
  );
  final int day;
  final String time;
  final int cents;
  final SampleCategory category;
  final SampleAccount account;

  String label(AppLocalizations strings) => switch (this) {
    coffee => strings.coffee,
    lunch => strings.lunch,
    transport => strings.transportName,
    groceries => strings.market,
    salary => strings.pay,
  };
}

abstract final class SampleLedger {
  static const income = 868000;
  static const expenses = 395836;
  static const budget = 550000;
  static const assetTotal = 2506352;
  static const debt = 102260;
  static const weekSpending = [0, 0, 0, 12680, 7150, 0, 0];

  static String money(
    AppLocalizations strings,
    int cents, {
    bool signed = false,
  }) {
    final units = NumberFormat.decimalPattern(strings.localeName)
        .format(cents.abs() ~/ 100);
    final decimals = (cents.abs() % 100).toString().padLeft(2, '0');
    final sign = cents < 0
        ? '−'
        : signed
        ? '+'
        : '';
    return '$sign¥$units.$decimals';
  }

  static String day(AppLocalizations strings, int day) =>
      strings.sampleDate(day);
}
