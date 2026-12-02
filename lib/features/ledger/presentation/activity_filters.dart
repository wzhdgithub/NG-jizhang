import 'package:accounting/core/money/money.dart';
import 'package:accounting/design_system/components.dart';
import 'package:accounting/design_system/ledger_dialog.dart';
import 'package:accounting/features/ledger/data/drift_ledger_repository.dart';
import 'package:accounting/features/ledger/domain/ledger.dart';
import 'package:accounting/features/ledger/domain/insight_models.dart';
import 'package:accounting/features/ledger/domain/ledger_management.dart';
import 'package:accounting/features/ledger/presentation/ledger_date_picker.dart';
import 'package:accounting/features/ledger/presentation/ledger_format.dart';
import 'package:accounting/features/ledger/presentation/management_components.dart';
import 'package:accounting/l10n/generated/app_localizations.dart';
import 'package:flutter/widgets.dart';

enum _Period {
  all,
  day,
  week,
  month,
  year,
  custom,
  monthlyReport,
  annualReport,
}

Future<DateRangeChoice?> choosePeriod(
  BuildContext context,
  DateRange? current, {
  bool allowAll = true,
  bool allowReports = false,
}) async {
  final strings = context.strings;
  final now = DateTime.now();
  final today = calendarDay(now);
  final monday = DateTime(now.year, now.month, now.day - (now.weekday - 1));
  final week = (start: monday, end: civilShift(monday, 7));
  final month = calendarMonth(now);
  final year = (start: DateTime(now.year), end: DateTime(now.year + 1));
  final selected = switch (current) {
    null => _Period.all,
    _ when current == today => _Period.day,
    _ when current == week => _Period.week,
    _ when current == month => _Period.month,
    _ when current == year => _Period.year,
    _ => _Period.custom,
  };
  final choice = await selectLedgerOption(context, strings.date, [
    if (allowAll) (_Period.all, strings.allDates),
    (_Period.day, strings.todayRange),
    (_Period.week, strings.week),
    (_Period.month, strings.thisMonth),
    (_Period.year, strings.yearRange),
    if (allowReports) ...[
      (_Period.monthlyReport, strings.monthlyReport),
      (_Period.annualReport, strings.annualReport),
    ],
    (_Period.custom, strings.customRange),
  ], isSelected: (item) => item == selected);
  if (choice == null || !context.mounted) return null;
  return switch (choice) {
    _Period.all => (range: null),
    _Period.day => (range: today),
    _Period.week => (range: week),
    _Period.month => (range: month),
    _Period.year => (range: year),
    _Period.custom => _customPeriod(context, current),
    _Period.monthlyReport || _Period.annualReport => _historicalPeriod(
      context,
      current?.start ?? today.start,
      yearly: choice == _Period.annualReport,
    ),
  };
}

typedef DateRangeChoice = ({DateRange? range});

Future<DateRangeChoice?> _historicalPeriod(
  BuildContext context,
  DateTime initial, {
  required bool yearly,
}) async {
  final selected = await pickLedgerPeriod(context, initial, yearly: yearly);
  if (selected == null) return null;
  return (
    range: yearly
        ? (start: selected, end: DateTime(selected.year + 1))
        : calendarMonth(selected),
  );
}

Future<DateRangeChoice?> _customPeriod(
  BuildContext context,
  DateRange? current,
) async {
  final range = await pickLedgerRange(context, initial: current);
  return range == null ? null : (range: range);
}

String orderLabel(AppLocalizations strings, EntryOrder order) =>
    switch (order) {
      EntryOrder.newest => strings.newestFirst,
      EntryOrder.oldest => strings.oldestFirst,
      EntryOrder.highest => strings.highestFirst,
      EntryOrder.lowest => strings.lowestFirst,
    };

Future<ActivityFilter?> showActivityFilters(
  BuildContext context,
  ActivityFilter current,
  LedgerCatalog catalog,
  List<LedgerTag> tags,
  List<BookProfile> books,
) async {
  final strings = context.strings;
  var global = current.bookId == null;
  var wallet = current.accountId ?? '';
  var category = current.categoryId ?? '';
  var tag = current.tagId ?? '';
  var kind = current.kind?.name ?? '';
  var flow = current.flow;
  var order = current.order;
  final currencies = <String, Currency>{
    for (final profile in books)
      profile.book.currency.code: profile.book.currency,
  };
  var valuation = current.valuationCurrency ?? '';
  var minimum = _amountText(
    currencies[valuation] ?? catalog.book.currency,
    current.minimum,
  );
  var maximum = _amountText(
    currencies[valuation] ?? catalog.book.currency,
    current.maximum,
  );
  ActivityFilter? result;

  Future<void> choose(
    BuildContext context,
    StateSetter redraw,
    String title,
    Iterable<(String, String)> options,
    ValueChanged<String> assign,
  ) async {
    final value = await selectLedgerOption<String>(context, title, [
      ('', strings.allOptions),
      ...options,
    ]);
    if (context.mounted && value != null) redraw(() => assign(value));
  }

  final ok = await showManagementForm(
    context,
    strings.filtersLabel,
    (dialog, redraw) => [
      LedgerSegments(
        values: [(false, strings.currentBookOnly), (true, strings.allBooks)],
        value: global,
        onChanged: (value) => redraw(() {
          if (value != global) {
            global = value;
            valuation = '';
            minimum = '';
            maximum = '';
            order = EntryOrder.newest;
          }
        }),
      ),
      LedgerButton(
        label:
            '${strings.wallet} · ${catalog.accounts.where((item) => item.id == wallet).firstOrNull?.name ?? strings.allOptions}',
        onPressed: () => choose(
          dialog,
          redraw,
          strings.wallet,
          catalog.accounts.map((item) => (item.id, item.name)),
          (value) => wallet = value,
        ),
      ),
      LedgerButton(
        label:
            '${strings.category} · ${catalog.categories[category]?.name ?? strings.allOptions}',
        onPressed: () => choose(
          dialog,
          redraw,
          strings.category,
          catalog.categoryProfiles.values
              .where((item) => item.mergedId == null)
              .map((item) => (item.category.id, item.category.name)),
          (value) => category = value,
        ),
      ),
      LedgerButton(
        label:
            '${strings.tagsLabel} · ${tags.where((item) => item.id == tag).firstOrNull?.name ?? strings.allOptions}',
        onPressed: () => choose(
          dialog,
          redraw,
          strings.tagsLabel,
          tags.map((item) => (item.id, item.name)),
          (value) => tag = value,
        ),
      ),
      LedgerButton(
        label:
            '${strings.transactionType} · ${kind.isEmpty ? (flow == CategoryKind.expense
                      ? strings.expense
                      : flow == CategoryKind.income
                      ? strings.income
                      : strings.allOptions) : ledgerKind(strings, TransactionKind.values.byName(kind))}',
        onPressed: () => choose(
          dialog,
          redraw,
          strings.transactionType,
          TransactionKind.values.map(
            (item) => (item.name, ledgerKind(strings, item)),
          ),
          (value) {
            kind = value;
            flow = null;
          },
        ),
      ),
      if (global)
        LedgerButton(
          label:
              '${strings.bookAmountScope} · ${valuation.isEmpty ? strings.allOptions : valuation}',
          onPressed: () => choose(
            dialog,
            redraw,
            strings.bookAmountScope,
            currencies.keys.map((code) => (code, code)),
            (value) {
              if (value != valuation) {
                valuation = value;
                minimum = '';
                maximum = '';
                order = EntryOrder.newest;
              }
            },
          ),
        ),
      if (!global || valuation.isNotEmpty) ...[
        LedgerTextField(
          key: ValueKey(('min', global, valuation)),
          label:
              '${strings.minAmount} · ${global ? valuation : catalog.book.currency.code}',
          initial: minimum,
          sensitiveAmount: true,
          keyboard: const TextInputType.numberWithOptions(decimal: true),
          onChanged: (value) => minimum = value,
        ),
        LedgerTextField(
          key: ValueKey(('max', global, valuation)),
          label:
              '${strings.maxAmount} · ${global ? valuation : catalog.book.currency.code}',
          initial: maximum,
          sensitiveAmount: true,
          keyboard: const TextInputType.numberWithOptions(decimal: true),
          onChanged: (value) => maximum = value,
        ),
      ] else
        Text(strings.multiCurrencyFilters),
      LedgerButton(
        label: orderLabel(strings, order),
        onPressed: () async {
          final value = await selectLedgerOption(dialog, strings.sortLabel, [
            for (final item in EntryOrder.values)
              if (!global ||
                  valuation.isNotEmpty ||
                  item == EntryOrder.newest ||
                  item == EntryOrder.oldest)
                (item, orderLabel(strings, item)),
          ]);
          if (dialog.mounted && value != null) redraw(() => order = value);
        },
      ),
    ],
    () async {
      final currency =
          (global ? currencies[valuation] : catalog.book.currency) ??
          catalog.book.currency;
      final low = _amount(currency, minimum);
      final high = _amount(currency, maximum);
      if ((low ?? 0) < 0 || high != null && high < (low ?? 0)) {
        throw const FormatException('Invalid amount range');
      }
      result = ActivityFilter(
        bookId: global ? null : catalog.book.id,
        range: current.range,
        text: current.text,
        accountId: _optional(wallet),
        categoryId: _optional(category),
        tagId: _optional(tag),
        kind: kind.isEmpty ? null : TransactionKind.values.byName(kind),
        flow: flow,
        includeCategoryChildren:
            category != current.categoryId || current.includeCategoryChildren,
        rawCategory: category == current.categoryId && current.rawCategory,
        valuationCurrency: global ? _optional(valuation) : null,
        minimum: low,
        maximum: high,
        order: order,
      );
    },
  );
  return ok ? result : null;
}

String? _optional(String value) => value.isEmpty ? null : value;
int? _amount(Currency currency, String text) =>
    text.trim().isEmpty ? null : Money.parse(currency, text.trim()).minor;
String _amountText(Currency currency, int? amount) =>
    amount == null ? '' : Money(currency, amount).toDecimal();
