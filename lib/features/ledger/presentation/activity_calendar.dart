import 'package:accounting/design_system/components.dart';
import 'package:accounting/design_system/tokens.dart';
import 'package:accounting/features/ledger/application/management_view_models.dart';
import 'package:accounting/features/ledger/domain/ledger.dart';
import 'package:accounting/features/ledger/domain/ledger_management.dart';
import 'package:accounting/features/ledger/presentation/ledger_format.dart';
import 'package:accounting/features/ledger/presentation/ledger_pages.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/icons/glyphs.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

class ActivityCalendar extends ConsumerStatefulWidget {
  const ActivityCalendar({super.key, required this.book, required this.onDate});
  final Book book;
  final ValueChanged<DateRange> onDate;

  @override
  ConsumerState<ActivityCalendar> createState() => _ActivityCalendarState();
}

class _ActivityCalendarState extends ConsumerState<ActivityCalendar> {
  DateTime _month = calendarMonth(DateTime.now()).start;
  int? _selected;

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final colors = context.tones;
    final count = DateTime(_month.year, _month.month + 1, 0).day;
    final offset = _month.weekday - 1;
    final weeks = (offset + count + 6) ~/ 7;
    final request = calendarTotalsProvider((
      bookId: widget.book.id,
      month: _month,
    ));
    final weekdays = [
      strings.mon,
      strings.tue,
      strings.wed,
      strings.thu,
      strings.fri,
      strings.sat,
      strings.sun,
    ];
    final head = ledgerDay(_month).substring(0, 7);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            LedgerIconButton(
              glyph: Glyphs.chevronBack,
              label: strings.previousMonth,
              onPressed: () => _step(-1),
            ),
            Expanded(
              child: Text(
                head,
                textAlign: TextAlign.center,
                style: LedgerType.section(colors.ink),
              ),
            ),
            LedgerIconButton(
              glyph: Glyphs.chevronForward,
              label: strings.nextMonth,
              onPressed: () => _step(1),
            ),
          ],
        ),
        const SizedBox(height: LedgerSpace.sm),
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
        LedgerResult(
          value: ref.watch(request),
          retry: () => ref.invalidate(request),
          builder: (totals) => Column(
            children: [
              for (var week = 0; week < weeks; week++)
                Row(
                  children: [
                    for (var column = 0; column < 7; column++)
                      Expanded(
                        child: _day(
                          week * 7 + column - offset + 1,
                          count,
                          totals,
                        ),
                      ),
                  ],
                ),
            ],
          ),
        ),
        const SizedBox(height: LedgerSpace.xs),
        LedgerButton(
          label: strings.viewMonth,
          onPressed: () {
            setState(() => _selected = null);
            widget.onDate(calendarMonth(_month));
          },
        ),
      ],
    );
  }

  Widget _day(int day, int last, Map<int, BookTotals> totals) {
    if (day < 1 || day > last) {
      return const SizedBox(height: LedgerSpace.controlHeight);
    }
    final colors = context.tones;
    final data = totals[day];
    final selected = day == _selected;
    final date = DateTime(_month.year, _month.month, day);

    return Semantics(
      label: ledgerDay(date),
      value: data == null
          ? null
          : ledgerMoney(
              widget.book.currency,
              data.income - data.expense,
              context.strings.localeName,
            ),
      selected: selected,
      child: prism.PressSurface(
        fill: selected ? colors.highlight : const Color(0x00000000),
        shape: RoundedRectangleBorder(borderRadius: LedgerSpace.tile),
        minimum: const BoxConstraints(minHeight: LedgerSpace.controlHeight),
        onPressed: () {
          setState(() => _selected = day);
          widget.onDate(calendarDay(date));
        },
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              day.toString(),
              style: LedgerType.body(
                selected ? colors.highlightInk : colors.ink,
              ),
            ),
            SizedBox(
              height: 4,
              child: data == null
                  ? null
                  : DecoratedBox(
                      decoration: BoxDecoration(
                        color: colors.accent,
                        shape: BoxShape.circle,
                      ),
                      child: const SizedBox.square(dimension: 4),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  void _step(int direction) {
    setState(() {
      _month = DateTime(_month.year, _month.month + direction);
      _selected = null;
    });
  }
}
