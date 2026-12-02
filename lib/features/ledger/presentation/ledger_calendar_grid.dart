import 'package:accounting/design_system/components.dart';
import 'package:accounting/design_system/motion_section.dart';
import 'package:accounting/design_system/tokens.dart';
import 'package:accounting/features/ledger/presentation/ledger_format.dart';
import 'package:accounting/features/security/presentation/privacy_scope.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

class LedgerCalendarGrid extends StatefulWidget {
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
  State<LedgerCalendarGrid> createState() => _LedgerCalendarGridState();
}

class _LedgerCalendarGridState extends State<LedgerCalendarGrid> {
  int _direction = 1;

  @override
  void didUpdateWidget(covariant LedgerCalendarGrid oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.month != widget.month) {
      _direction = widget.month.compareTo(oldWidget.month);
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final colors = context.tones;
    final month = widget.month;
    final direction = Directionality.of(context) == TextDirection.rtl ? -1 : 1;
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
        LedgerSection(
          child: LedgerMotionSwap(
            key: ValueKey(AmountPrivacy.hides(context)),
            offset: Offset(.22 * _direction * direction, 0),
            duration: LedgerMotion.standard,
            alignment: Alignment.topCenter,
            child: Column(
              key: ValueKey((month.year, month.month)),
              children: [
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
            ),
          ),
        ),
      ],
    );
  }

  Widget _day(BuildContext context, int day, int last, DateTime today) {
    if (day < 1 || day > last) {
      return const SizedBox(height: LedgerSpace.controlHeight);
    }
    final colors = context.tones;
    final month = widget.month;
    final start = widget.start;
    final end = widget.end;
    final markers = widget.markers;
    final date = DateTime(month.year, month.month, day);
    final edge = sameCalendarDate(date, start) || sameCalendarDate(date, end);
    final inRange =
        !edge &&
        start != null &&
        end != null &&
        date.isAfter(start) &&
        date.isBefore(end);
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
      child: AnimatedContainer(
        duration: LedgerMotion.duration(context, LedgerMotion.quick),
        curve: LedgerMotion.enter,
        decoration: BoxDecoration(color: fill, borderRadius: LedgerSpace.tile),
        child: prism.PressSurface(
          fill: const Color(0x00000000),
          shape: RoundedRectangleBorder(borderRadius: LedgerSpace.tile),
          minimum: const BoxConstraints(minHeight: LedgerSpace.controlHeight),
          onPressed: () {
            LedgerMotion.haptic(context);
            widget.onSelected(date);
          },
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('$day', style: LedgerType.body(ink)),
                AnimatedScale(
                  duration: LedgerMotion.duration(context, LedgerMotion.quick),
                  curve: LedgerMotion.enter,
                  scale: markers.containsKey(day) ? 1 : 0,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: edge ? ink : colors.accent,
                      shape: BoxShape.circle,
                    ),
                    child: const SizedBox.square(dimension: 4),
                  ),
                ),
              ],
            ),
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
