import 'package:accounting/features/ledger/domain/ledger.dart';
import 'package:accounting/features/ledger/domain/ledger_management.dart';
import 'package:accounting/l10n/generated/app_localizations.dart';
import 'package:flutter/widgets.dart';

List<CategoryPreset> defaultCategoryPresets(String language) {
  final current = lookupAppLocalizations(Locale(language));
  final alternate = lookupAppLocalizations(
    Locale(language == 'zh' ? 'en' : 'zh'),
  );
  PresetCategoryName names(String Function(AppLocalizations) label) =>
      (name: label(current), alternate: label(alternate));

  CategoryPreset group(
    CategoryKind kind,
    String Function(AppLocalizations) label,
    LedgerSymbol symbol,
    LedgerTint tint, [
    List<String Function(AppLocalizations)> children = const [],
  ]) => (
    kind: kind,
    label: names(label),
    decoration: (symbol: symbol, tint: tint),
    children: children.map(names).toList(),
  );

  const expense = CategoryKind.expense;
  const income = CategoryKind.income;
  return [
    group(expense, (s) => s.food, LedgerSymbol.food, LedgerTint.green, [
      (s) => s.presetBreakfast,
      (s) => s.presetLunch,
      (s) => s.presetDinner,
      (s) => s.presetTakeaway,
      (s) => s.presetSnacks,
    ]),
    group(
      expense,
      (s) => s.transport,
      LedgerSymbol.transport,
      LedgerTint.blue,
      [
        (s) => s.presetTransit,
        (s) => s.presetTaxi,
        (s) => s.presetFuel,
        (s) => s.presetParking,
      ],
    ),
    group(
      expense,
      (s) => s.shopping,
      LedgerSymbol.shopping,
      LedgerTint.purple,
      [
        (s) => s.presetClothing,
        (s) => s.presetElectronics,
        (s) => s.presetPersonalCare,
      ],
    ),
    group(expense, (s) => s.presetHousing, LedgerSymbol.home, LedgerTint.clay, [
      (s) => s.presetRent,
      (s) => s.presetUtilities,
      (s) => s.presetPropertyFees,
      (s) => s.presetRepairs,
    ]),
    group(
      expense,
      (s) => s.presetHousehold,
      LedgerSymbol.shopping,
      LedgerTint.green,
      [
        (s) => s.presetEssentials,
        (s) => s.presetGroceries,
        (s) => s.presetHomeSupplies,
      ],
    ),
    group(
      expense,
      (s) => s.presetCommunications,
      LedgerSymbol.phone,
      LedgerTint.blue,
      [(s) => s.presetMobile, (s) => s.presetInternet],
    ),
    group(
      expense,
      (s) => s.presetHealth,
      LedgerSymbol.health,
      LedgerTint.clay,
      [
        (s) => s.presetMedicalVisits,
        (s) => s.presetMedication,
        (s) => s.presetCheckups,
      ],
    ),
    group(
      expense,
      (s) => s.presetEducation,
      LedgerSymbol.book,
      LedgerTint.blue,
      [(s) => s.presetBooks, (s) => s.presetCourses, (s) => s.presetTuition],
    ),
    group(
      expense,
      (s) => s.presetLeisure,
      LedgerSymbol.leisure,
      LedgerTint.purple,
      [
        (s) => s.presetShows,
        (s) => s.presetGames,
        (s) => s.presetSports,
        (s) => s.presetSubscriptions,
      ],
    ),
    group(expense, (s) => s.presetSocial, LedgerSymbol.gift, LedgerTint.clay, [
      (s) => s.presetGifts,
      (s) => s.presetRedPackets,
      (s) => s.presetGatherings,
    ]),
    group(
      expense,
      (s) => s.presetTravel,
      LedgerSymbol.travel,
      LedgerTint.blue,
      [(s) => s.presetAdmission, (s) => s.presetLodging],
    ),
    group(expense, (s) => s.other, LedgerSymbol.wallet, LedgerTint.gray),
    group(income, (s) => s.salary, LedgerSymbol.income, LedgerTint.green),
    group(income, (s) => s.presetBonus, LedgerSymbol.gift, LedgerTint.clay, [
      (s) => s.presetAnnualBonus,
      (s) => s.presetPerformanceBonus,
    ]),
    group(
      income,
      (s) => s.presetSideWork,
      LedgerSymbol.person,
      LedgerTint.blue,
      [(s) => s.presetFreelance, (s) => s.presetRoyalties],
    ),
    group(
      income,
      (s) => s.presetSubsidy,
      LedgerSymbol.wallet,
      LedgerTint.purple,
    ),
    group(
      income,
      (s) => s.presetInvestment,
      LedgerSymbol.chart,
      LedgerTint.green,
      [(s) => s.presetInterest, (s) => s.presetDividends],
    ),
    group(income, (s) => s.other, LedgerSymbol.income, LedgerTint.gray, [
      (s) => s.presetResale,
      (s) => s.presetReceivedGifts,
    ]),
  ];
}
