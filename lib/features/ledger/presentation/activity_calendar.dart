import 'package:accounting/design_system/components.dart';
import 'package:accounting/design_system/tokens.dart';
import 'package:accounting/features/ledger/application/management_view_models.dart';
import 'package:accounting/features/ledger/domain/ledger.dart';
import 'package:accounting/features/ledger/domain/ledger_management.dart';
import 'package:accounting/features/ledger/presentation/ledger_calendar_grid.dart';
import 'package:accounting/features/ledger/presentation/ledger_date_picker.dart';
import 'package:accounting/features/ledger/presentation/ledger_format.dart';
import 'package:accounting/features/ledger/presentation/ledger_pages.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/icons/glyphs.dart';

class ActivityCalendar extends ConsumerStatefulWidget {
  const ActivityCalendar({super.key, required this.book, required this.onDate});
  final Book book;
  final ValueChanged<DateRange> onDate;

  @override
  ConsumerState<ActivityCalendar> createState() => _ActivityCalendarState();
}

class _ActivityCalendarState extends ConsumerState<ActivityCalendar> {
  DateTime _month = calendarMonth(DateTime.now()).start;
  DateTime? _selected;

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final request = calendarTotalsProvider((
      bookId: widget.book.id,
      month: _month,
    ));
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
            const SizedBox(width: LedgerSpace.xs),
            Expanded(
              child: LedgerButton(
                label: ledgerMonthLabel(_month),
                onPressed: () async {
                  final month = await pickLedgerPeriod(
                    context,
                    _month,
                    yearly: false,
                  );
                  if (mounted && month != null) setState(() => _month = month);
                },
              ),
            ),
            const SizedBox(width: LedgerSpace.xs),
            LedgerIconButton(
              glyph: Glyphs.chevronForward,
              label: strings.nextMonth,
              onPressed: () => _step(1),
            ),
          ],
        ),
        const SizedBox(height: LedgerSpace.sm),
        LedgerResult(
          value: ref.watch(request),
          retry: () => ref.invalidate(request),
          builder: (totals) => LedgerCalendarGrid(
            month: _month,
            start: _selected,
            markers: {
              for (final (day, total) in totals.entries.map(
                (row) => (row.key, row.value),
              ))
                day: visibleLedgerMoney(
                  context,
                  widget.book.currency,
                  total.income - total.expense,
                  strings.localeName,
                ),
            },
            onSelected: (day) {
              setState(() => _selected = day);
              widget.onDate(calendarDay(day));
            },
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

  void _step(int direction) {
    final next = DateTime(_month.year, _month.month + direction);
    if (next.year >= 1 && next.year <= 9999) setState(() => _month = next);
  }
}
