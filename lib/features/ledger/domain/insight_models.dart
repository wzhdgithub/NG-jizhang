import 'package:accounting/core/money/money.dart';
import 'package:accounting/features/ledger/domain/ledger.dart';
import 'package:accounting/features/ledger/domain/ledger_management.dart';

enum ReportGrain { day, week, month, year }

typedef ReportScope = ({String? bookId, Currency currency});
typedef TrendPoint = ({DateRange range, BookTotals flow, BigInt netAssets});
typedef ExpenseSlice = ({String bookId, String id, String name, BigInt minor});
typedef BudgetPlan = ({
  String id,
  String bookId,
  String? categoryId,
  DateRange range,
  int minor,
  bool monthly,
  bool rollover,
  int revision,
});

typedef BudgetStatus = ({
  BudgetPlan plan,
  String? category,
  BigInt spent,
  BigInt carried,
  BigInt remaining,
  BigInt daily,
  int daysLeft,
});

int civilDays(DateTime from, DateTime to) => DateTime.utc(
  to.year,
  to.month,
  to.day,
).difference(DateTime.utc(from.year, from.month, from.day)).inDays;

DateTime civilShift(DateTime day, int offset) =>
    DateTime(day.year, day.month, day.day + offset);

typedef ReportPeriods = ({
  DateRange current,
  DateRange previous,
  DateRange annual,
});

ReportPeriods reportPeriods(DateRange selected, {DateTime? asOf}) {
  final previous = previousReport(selected);
  final annual = annualComparison(selected);
  final day = asOf == null ? null : calendarDay(asOf.toLocal());
  if (day == null ||
      day.start.isBefore(selected.start) ||
      !day.start.isBefore(selected.end)) {
    return (current: selected, previous: previous, annual: annual);
  }
  final cutoff = day.end.isBefore(selected.end) ? day.end : selected.end;
  final days = civilDays(selected.start, cutoff);
  DateRange align(DateRange baseline) {
    final end = civilShift(baseline.start, days);
    return (
      start: baseline.start,
      end: end.isBefore(baseline.end) ? end : baseline.end,
    );
  }

  return (
    current: (start: selected.start, end: cutoff),
    previous: align(previous),
    annual: align(annual),
  );
}

ReportGrain reportGrainFor(DateRange range, ReportGrain requested) {
  final days = civilDays(range.start, range.end);
  return days > 3650
      ? ReportGrain.year
      : days > 620 && requested.index < ReportGrain.month.index
      ? ReportGrain.month
      : days > 90 && requested == ReportGrain.day
      ? ReportGrain.week
      : requested;
}

List<DateRange> reportWindows(DateRange range, ReportGrain requested) {
  if (!range.start.isBefore(range.end)) {
    throw ArgumentError('Invalid report range');
  }
  final grain = reportGrainFor(range, requested);
  final result = <DateRange>[];
  var cursor = range.start;
  while (cursor.isBefore(range.end)) {
    final next = switch (grain) {
      ReportGrain.day => civilShift(cursor, 1),
      ReportGrain.week => civilShift(cursor, 8 - cursor.weekday),
      ReportGrain.month => DateTime(cursor.year, cursor.month + 1),
      ReportGrain.year => DateTime(cursor.year + 1),
    };
    final end = next.isBefore(range.end) ? next : range.end;
    result.add((start: cursor, end: end));
    cursor = end;
  }
  return result;
}

DateRange previousReport(DateRange range) {
  final from = range.start;
  final to = range.end;
  if (from.day == 1 && to.day == 1) {
    final months = (to.year - from.year) * 12 + to.month - from.month;
    final previous = DateTime(from.year, from.month - months);
    return (start: previous, end: from);
  }
  return (start: civilShift(from, -civilDays(from, to)), end: from);
}

DateRange annualComparison(DateRange range) {
  if (range.start.day == 1 && range.end.day == 1) {
    return (
      start: DateTime(range.start.year - 1, range.start.month),
      end: DateTime(range.end.year - 1, range.end.month),
    );
  }
  DateTime lastYear(DateTime date) {
    final lastDay = DateTime(date.year - 1, date.month + 1, 0).day;
    return DateTime(date.year - 1, date.month, date.day.clamp(1, lastDay));
  }

  return (
    start: lastYear(range.start),
    end: civilShift(lastYear(civilShift(range.end, -1)), 1),
  );
}

BigInt? changeInBasisPoints(BigInt current, BigInt baseline) =>
    baseline == BigInt.zero
    ? null
    : roundRatio((current - baseline) * BigInt.from(10000), baseline.abs());
