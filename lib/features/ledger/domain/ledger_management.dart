import 'package:accounting/core/money/money.dart';
import 'package:accounting/features/ledger/domain/ledger.dart';

enum BookPurpose { personal, family, travel, custom }

enum WalletType {
  cash,
  bank,
  wechat,
  alipay,
  creditCard,
  credit,
  investment,
  virtual,
  borrowed,
  lent,
  custom,
  customLiability;

  AccountKind get side => switch (this) {
    creditCard ||
    credit ||
    borrowed ||
    customLiability => AccountKind.liability,
    _ => AccountKind.asset,
  };

  bool get revolving => this == creditCard || this == credit;
}

enum LedgerSymbol {
  book,
  wallet,
  food,
  transport,
  shopping,
  income,
  chart,
  person,
  home,
  phone,
  health,
  leisure,
  gift,
  travel,
}

enum LedgerTint { green, blue, clay, purple, gray }

enum EntryOrder { newest, oldest, highest, lowest }

typedef LedgerDecoration = ({LedgerSymbol symbol, LedgerTint tint});
typedef PresetCategoryName = ({String name, String alternate});
typedef CategoryPreset = ({
  CategoryKind kind,
  PresetCategoryName label,
  LedgerDecoration decoration,
  List<PresetCategoryName> children,
});
typedef BookProfile = ({
  Book book,
  BookPurpose purpose,
  LedgerDecoration decoration,
});
typedef CategoryProfile = ({
  Category category,
  String? parentId,
  String? mergedId,
  int position,
  bool hidden,
  bool archived,
  LedgerDecoration decoration,
});
typedef LedgerTag = ({String id, String bookId, String name, bool archived});

typedef WalletProfile = ({
  Account account,
  WalletType type,
  bool archived,
  int? limitMinor,
  int? statementDay,
  int? paymentDay,
  bool reminder,
  ExchangeRate? valuationRate,
});
typedef WalletBalance = ({WalletProfile wallet, BigInt minor});

extension WalletEconomicBalance on WalletBalance {
  BigInt get economicMinor =>
      wallet.account.kind == AccountKind.asset ? minor : -minor;
}

typedef AssetPosition = ({
  Currency currency,
  BigInt assets,
  BigInt liabilities,
});
typedef Portfolio = ({
  List<WalletBalance> balances,
  List<AssetPosition> native,
  AssetPosition? valued,
});
typedef DateRange = ({DateTime start, DateTime end});

final class WalletSettings {
  const WalletSettings({
    required this.name,
    required this.type,
    this.archived = false,
    this.limitMinor,
    this.statementDay,
    this.paymentDay,
    this.reminder = false,
    this.valuationRate,
  });

  final String name;
  final WalletType type;
  final bool archived;
  final int? limitMinor;
  final int? statementDay;
  final int? paymentDay;
  final bool reminder;
  final ExchangeRate? valuationRate;

  void validate() {
    if (name.trim().isEmpty ||
        (limitMinor != null && (limitMinor! <= 0 || !type.revolving)) ||
        (statementDay != null &&
            (!type.revolving || statementDay! < 1 || statementDay! > 31)) ||
        (paymentDay != null &&
            (!type.revolving || paymentDay! < 1 || paymentDay! > 31)) ||
        (reminder && paymentDay == null)) {
      throw const LedgerException(LedgerError.invalidManagement);
    }
    if (limitMinor != null) checkedMinor(BigInt.from(limitMinor!));
  }
}

typedef EntrySelection = ({String id, String version});

final class ActivityFilter {
  const ActivityFilter({
    this.bookId,
    this.range,
    this.text = '',
    this.accountId,
    this.categoryId,
    this.tagId,
    this.kind,
    this.minimum,
    this.maximum,
    this.valuationCurrency,
    this.order = EntryOrder.newest,
    this.flow,
    this.includeCategoryChildren = true,
    this.rawCategory = false,
  });

  final String? bookId;
  final DateRange? range;
  final String text;
  final String? accountId;
  final String? categoryId;
  final String? tagId;
  final TransactionKind? kind;
  final int? minimum;
  final int? maximum;
  final String? valuationCurrency;
  final EntryOrder order;
  final CategoryKind? flow;
  final bool includeCategoryChildren;
  final bool rawCategory;

  ActivityFilter change({required DateRange? range, required String text}) =>
      ActivityFilter(
        bookId: bookId,
        range: range,
        text: text,
        accountId: accountId,
        categoryId: categoryId,
        tagId: tagId,
        kind: kind,
        minimum: minimum,
        maximum: maximum,
        valuationCurrency: valuationCurrency,
        order: order,
        flow: flow,
        includeCategoryChildren: includeCategoryChildren,
        rawCategory: rawCategory,
      );
}

DateRange calendarDay(DateTime day) => (
  start: DateTime(day.year, day.month, day.day),
  end: DateTime(day.year, day.month, day.day + 1),
);

DateTime nextMonthlyPayment(DateTime now, int day) {
  DateTime forMonth(int offset) {
    final month = DateTime(now.year, now.month + offset);
    final last = DateTime(month.year, month.month + 1, 0).day;
    return DateTime(month.year, month.month, day.clamp(1, last));
  }

  final current = forMonth(0);
  return current.isBefore(calendarDay(now).start) ? forMonth(1) : current;
}

DateRange calendarMonth(DateTime month) => (
  start: DateTime(month.year, month.month),
  end: DateTime(month.year, month.month + 1),
);
