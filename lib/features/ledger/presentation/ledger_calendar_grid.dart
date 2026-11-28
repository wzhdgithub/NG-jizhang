import 'package:accounting/design_system/components.dart';
import 'package:accounting/design_system/tokens.dart';
import 'package:accounting/features/ledger/presentation/ledger_format.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

class LedgerCalendarGrid extends StatelessWidget {
  const LedgerCalendarGrid({
    super.key,
    required this.month,
    required this.onSelected,
    this.start,
    this.end,
    this.markers = const {},
  });

  final DateTime month;
  final DateTime? start;
  final DateTime? end;
  final ValueChanged<DateTime> onSelected;
  final Map<int, String> markers;

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final colors = context.tones;
    final offset = DateTime(month.year, month.month).weekday - 1;
    final days = DateTime(month.year, month.month + 1, 0).day;
    final weeks = (offset + days + 6) ~/ 7;
    final weekdays = [
      strings.mon,
      strings.tue,
      strings.wed,
      strings.thu,
      strings.fri,
      strings.sat,
      strings.sun,
    ];
    final today = DateTime.now();
    return Column(
      children: [
        Row(
          children: [
            for (final day in weekdays)
              Expanded(
                child: Text(
                  day,
                  textAlign: TextAlign.center,
                  style: LedgerType.label(colors.muted),
                ),
              ),
          ],
        ),
        const SizedBox(height: LedgerSpace.xxs),
        for (var week = 0; week < weeks; week++)
          Row(
            children: [
              for (var column = 0; column < 7; column++)
                Expanded(
                  child: _day(
                    context,
                    week * 7 + column - offset + 1,
                    days,
                    today,
                  ),
                ),
            ],
          ),
      ],
    );
  }

  Widget _day(BuildContext context, int day, int last, DateTime today) {
    if (day < 1 || day > last) {
      return const SizedBox(height: LedgerSpace.controlHeight);
    }
    final colors = context.tones;
    final date = DateTime(month.year, month.month, day);
    final edge = sameCalendarDate(date, start) || sameCalendarDate(date, end);
    final inRange =
        !edge &&
        start != null &&
        end != null &&
        date.isAfter(start!) &&
        date.isBefore(end!);
    final isToday = sameCalendarDate(date, today);
    final fill = edge
        ? colors.accent
        : inRange
        ? colors.highlight
        : const Color(0x00000000);
    final ink = edge
        ? colors.accentInk
        : isToday
        ? colors.accent
        : colors.ink;
    return Semantics(
      label: ledgerDay(date),
      value: markers[day],
      selected: edge || inRange,
      child: prism.PressSurface(
        fill: fill,
        shape: RoundedRectangleBorder(borderRadius: LedgerSpace.tile),
        minimum: const BoxConstraints(minHeight: LedgerSpace.controlHeight),
        onPressed: () => onSelected(date),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('$day', style: LedgerType.body(ink)),
              if (markers.containsKey(day))
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: edge ? ink : colors.accent,
                    shape: BoxShape.circle,
                  ),
                  child: const SizedBox.square(dimension: 4),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

bool sameCalendarDate(DateTime? a, DateTime? b) =>
    a != null &&
    b != null &&
    (a.year, a.month, a.day) == (b.year, b.month, b.day);
