import 'dart:convert';

import 'package:accounting/core/database/ledger_database.dart';
import 'package:accounting/core/money/money.dart';
import 'package:accounting/features/ledger/data/drift_ledger_repository.dart';
import 'package:accounting/features/ledger/domain/ledger.dart';
import 'package:accounting/features/ledger/domain/insight_models.dart';
import 'package:accounting/features/ledger/domain/ledger_management.dart';
import 'package:flutter/services.dart';

const widgetChannel = MethodChannel('dev.localfinance.accounting/widgets');

const widgetKinds = [
  'quick',
  'capture',
  'today',
  'monthly',
  'budget',
  'diary',
  'trend',
  'assets',
  'categories',
  'recent',
  'tools',
  'goal',
];

bool widgetHasData(String kind) =>
    kind != 'quick' && kind != 'capture' && kind != 'tools';

typedef WidgetJson = Map<String, Object?>;

class WidgetData {
  WidgetData(this.database, this.repository, this.now, this.language);
  final LedgerDatabase database;
  final DriftLedgerRepository repository;
  final DateTime now;
  final String language;

  String label(String chinese, String english) =>
      language == 'zh' ? chinese : english;

  Future<Map<String, WidgetJson>> batch(Map<String, WidgetJson> configs) =>
      database.transaction(() async {
        final books = (await repository.bookProfiles())
            .map((b) => b.book)
            .toList();
        final cache = <String, WidgetJson>{};
        final output = <String, WidgetJson>{};
        for (final MapEntry(key: id, value: config) in configs.entries) {
          final key = jsonEncode([
            for (final field in [
              'kind',
              'book',
              'currency',
              'period',
              'budget',
              'wallet',
              'target',
              'goal',
            ])
              config[field],
          ]);
          output[id] = cache[key] ??= await _snapshot(config, books);
        }
        return output;
      });

  String _monthDay(DateTime value) => '${value.month}/${value.day}';

  String _billTime(DateTime value) =>
      '${_monthDay(value)} ${value.toIso8601String().substring(11, 16)}';

  String _kindLabel(TransactionKind kind) => switch (kind) {
    TransactionKind.expense => label('支出', 'Expense'),
    TransactionKind.income => label('收入', 'Income'),
    TransactionKind.transfer => label('转账', 'Transfer'),
    TransactionKind.refund => label('退款', 'Refund'),
    _ => label('余额变动', 'Balance change'),
  };

  Future<WidgetJson> _snapshot(WidgetJson config, List<Book> books) async {
    final kind = config['kind'] as String;
    if (!widgetHasData(kind)) return {};
    final book = books.where((book) => book.id == config['book']).firstOrNull;
    if (book == null && config['book'] != null) {
      return {'empty': label('账本不可用，请重新配置', 'Book unavailable · reconfigure')};
    }
    final currency =
        book?.currency ??
        books
            .where((book) => book.currency.code == config['currency'])
            .firstOrNull
            ?.currency ??
        books.firstOrNull?.currency;
    if (currency == null) return {'empty': label('暂无账本', 'No books yet')};
    if (book == null &&
        config['currency'] != null &&
        currency.code != config['currency']) {
      return {
        'empty': label('币种不可用，请重新配置', 'Currency unavailable · reconfigure'),
      };
    }
    final ReportScope scope = (bookId: book?.id, currency: currency);
    final day = calendarDay(now);
    final monday = civilShift(day.start, 1 - day.start.weekday);
    final month = DateTime(now.year, now.month);
    final year = DateTime(now.year);
    final DateRange range = kind == 'monthly'
        ? (start: month, end: DateTime(now.year, now.month + 1))
        : switch (config['period']) {
            'week' => (start: monday, end: civilShift(monday, 7)),
            'year' => (start: year, end: DateTime(now.year + 1)),
            _ => (start: month, end: DateTime(now.year, now.month + 1)),
          };
    final current = reportPeriods(range, asOf: now).current;
    final unfiltered =
        kind == 'diary' || (kind == 'recent' && config['currency'] == null);
    final all = label('全部账本', 'All books');
    final result = <String, Object?>{
      'scope': book?.name ?? (unfiltered ? all : '$all · ${currency.code}'),
      'currency': currency.code,
      'scale': currency.scale,
    };
    switch (kind) {
      case 'today':
        final data = await repository.widgetDaily(scope, day);
        result.addAll({
          'value': data.flow.expense.toString(),
          'subtitle': label(
            '今日共 ${data.count} 笔',
            data.count == 1 ? '1 bill today' : '${data.count} bills today',
          ),
        });
      case 'monthly':
        final flow = await repository.widgetFlow(scope, current);
        result['metrics'] = [
          _metric(label('收入', 'Income'), flow.income),
          _metric(label('支出', 'Expenses'), flow.expense),
          _metric(label('结余', 'Balance'), flow.income - flow.expense),
        ];
        final denominator = flow.income.abs() + flow.expense.abs();
        if (denominator > BigInt.zero &&
            !flow.income.isNegative &&
            !flow.expense.isNegative) {
          result['progress'] = _ratio(flow.income, denominator);
        }
      case 'budget':
        final candidates = book == null
            ? books.where((item) => item.currency == currency)
            : [book];
        var used = BigInt.zero;
        var limit = BigInt.zero;
        for (final item in candidates) {
          final budgets = await repository.budgets(item.id, now);
          final active = budgets.where(
            (value) =>
                !day.start.isBefore(value.plan.range.start) &&
                day.start.isBefore(value.plan.range.end),
          );
          final budget = active
              .where(
                (value) => config['budget'] == null
                    ? value.plan.categoryId == null
                    : value.plan.id == config['budget'],
              )
              .firstOrNull;
          if (budget == null) continue;
          used += budget.spent.isNegative ? BigInt.zero : budget.spent;
          limit += BigInt.from(budget.plan.minor) + budget.carried;
        }
        if (limit <= BigInt.zero) {
          result['empty'] = label('暂无适用预算', 'No applicable budget');
        } else {
          result.addAll({
            'value': (limit - used).toString(),
            'subtitle': label('剩余预算', 'Remaining budget'),
            'progress': _ratio(used, limit),
            'progressLabel': label('已用', 'Used'),
            'secondary': limit.toString(),
          });
        }
      case 'diary':
        String date(DateTime value) => value.toIso8601String().substring(0, 10);
        final days = (await repository.widgetDiary(book?.id, now)).toSet();
        var start = day.start;
        final today = days.contains(date(start));
        if (!today) start = civilShift(start, -1);
        var streak = 0;
        while (days.contains(date(civilShift(start, -streak)))) {
          streak++;
        }
        result.addAll({
          'headline': label('${days.length} 天', '${days.length} days'),
          'subtitle': label('连续 $streak 天', '$streak-day streak'),
          'status': today
              ? label('今日已打卡', 'Logged today')
              : label('今日待记账', 'Ready to log today'),
          'days': [
            for (var i = 0; i < 7; i++)
              {
                'label': language == 'zh'
                    ? '一二三四五六日'[i]
                    : ['M', 'T', 'W', 'T', 'F', 'S', 'S'][i],
                'checked': days.contains(date(civilShift(monday, i))),
              },
          ],
        });
      case 'trend':
      case 'assets':
        final assets = kind == 'assets';
        final grain = switch (config['period']) {
          'week' => ReportGrain.day,
          'year' => ReportGrain.month,
          _ => ReportGrain.week,
        };
        final trend = await repository.widgetTrend(
          scope,
          range,
          grain,
          now,
          assets: assets,
        );
        final values = <BigInt>[
          if (assets) trend.opening,
          for (final point in trend.points)
            assets ? point.netAssets : point.flow.expense,
        ];
        final total = assets
            ? values.last
            : values.fold(BigInt.zero, (sum, value) => sum + value);
        result.addAll({
          'value': total.toString(),
          'secondary':
              (total - (assets ? trend.opening : trend.previous.expense))
                  .toString(),
          'subtitle': assets
              ? label('期间净资产变动', 'Net change')
              : label('较上期变动', 'Change vs prior period'),
          'chart': [for (final value in values) value.toDouble()],
          if (!assets)
            'ticks': [
              for (final point in trend.points) _monthDay(point.range.start),
            ],
        });
      case 'categories':
        final categories = await repository.widgetCategories(scope, current);
        final positive = categories
            .where((item) => item.minor > BigInt.zero)
            .toList();
        final total = positive.fold(
          BigInt.zero,
          (sum, value) => sum + value.minor,
        );
        if (total == BigInt.zero) {
          result['empty'] = label('本期暂无净支出', 'No net expenses in this period');
        } else {
          result['slices'] = [
            for (final item in positive.take(3))
              {'label': item.name, 'share': _ratio(item.minor, total)},
            if (positive.length > 3)
              {
                'label': label('其他', 'Other'),
                'share': _ratio(
                  positive
                      .skip(3)
                      .fold(BigInt.zero, (sum, item) => sum + item.minor),
                  total,
                ),
              },
          ];
        }
      case 'recent':
        final rows = await repository.searchActivity(
          ActivityFilter(
            bookId: book?.id,
            range: current,
            valuationCurrency: unfiltered ? null : currency.code,
          ),
          limit: 7,
        );
        result['rows'] = [
          for (final row in rows)
            {
              'id': row.entry.cursor.id,
              'currency': row.bookCurrency.code,
              'scale': row.bookCurrency.scale,
              'title':
                  (row.entry.memo?.isNotEmpty == true
                      ? row.entry.memo
                      : row.categoryName) ??
                  _kindLabel(row.entry.kind),
              'subtitle': _billTime(row.entry.cursor.occurredAt.toLocal()),
              'value': BigInt.from(
                row.entry.kind == TransactionKind.expense ||
                        row.entry.kind == TransactionKind.transfer
                    ? -row.worth
                    : row.worth,
              ).toString(),
            },
        ];
        if (rows.isEmpty) {
          result['empty'] = label('本期暂无账单', 'No bills in this period');
        }
      case 'goal':
        final wallet = config['wallet'];
        final target =
            BigInt.tryParse(config['target']?.toString() ?? '') ?? BigInt.zero;
        if (wallet == null ||
            target <= BigInt.zero ||
            target > sqliteMaxMinor) {
          result['empty'] = label(
            '设定目标并关联储蓄账户',
            'Set a target and link a savings account',
          );
          break;
        }
        final owner = book == null
            ? null
            : (await repository.wallets(book.id))
                  .where((item) => item.account.id == wallet)
                  .firstOrNull;
        if (owner == null ||
            owner.archived ||
            owner.account.kind != AccountKind.asset) {
          result['empty'] = label('目标账户不可用', 'Goal account unavailable');
          break;
        }
        final portfolio = await repository.portfolio(book!.id);
        final saved = portfolio.balances
            .where((item) => item.wallet.account.id == wallet)
            .firstOrNull;
        final balance = saved?.minor ?? BigInt.zero;
        result.addAll({
          'title': config['goal'],
          'currency': owner.account.currency.code,
          'scale': owner.account.currency.scale,
          'value': balance.toString(),
          'secondary': (target > balance ? target - balance : BigInt.zero)
              .toString(),
          'target': target.toString(),
          'targetLabel': label('目标', 'Target'),
          'subtitle': label('仍需攒下', 'Still to save'),
          'progress': _ratio(balance, target),
        });
    }
    return result;
  }
}

WidgetJson _metric(String label, BigInt minor) => {
  'label': label,
  'value': minor.toString(),
};
double _ratio(BigInt value, BigInt total) =>
    value.toDouble() / total.toDouble();

Future<bool> publishWidgetData(
  LedgerDatabase database, {
  required bool background,
}) async {
  final requests = await widgetChannel.invokeMapMethod<String, Object?>(
    'requests',
  );
  if (requests == null) return true;
  final configs = (jsonDecode(
    requests['configs']! as String,
  ) as Map<String, dynamic>).cast<String, WidgetJson>();
  if (configs.isEmpty) return true;
  final values = await WidgetData(
    database,
    DriftLedgerRepository(database),
    DateTime.now(),
    requests['language']! as String,
  ).batch(configs);
  return await widgetChannel.invokeMethod<bool>('publish', {
        'generation': requests['generation'],
        'language': requests['language'],
        'snapshots': jsonEncode(values),
        'background': background,
      }) ==
      true;
}
