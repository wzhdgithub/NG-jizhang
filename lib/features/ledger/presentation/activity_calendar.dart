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
  const ActivityCalendar({
    super.key,
    required this.book,
    required this.filter,
    required this.onDate,
  });
  final Book book;
  final ActivityFilter filter;
  final ValueChanged<DateRange> onDate;

  @override
  ConsumerState<ActivityCalendar> createState() => _ActivityCalendarState();
}

class _ActivityCalendarState extends ConsumerState<ActivityCalendar> {
  late DateTime _month = calendarMonth(
    widget.filter.range?.start.toLocal() ?? DateTime.now(),
  ).start;

  @override
  void didUpdateWidget(ActivityCalendar oldWidget) {
    super.didUpdateWidget(oldWidget);
    final range = widget.filter.range;
    if (range != null && range != oldWidget.filter.range) {
      _month = calendarMonth(range.start.toLocal()).start;
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final range = widget.filter.range;
    final selected = range?.start.toLocal();
    final singleDay =
        selected != null &&
        range!.end.isAtSameMomentAs(calendarDay(selected).end);
    final request = calendarTotalsProvider((
      filter: widget.filter,
      month: _month,
    ));
    final result = ref.watch(request);
    final totals = result.value;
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
                animateLabel: true,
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
        LedgerCalendarGrid(
          month: _month,
          start: singleDay ? selected : null,
          markers: {
            if (totals != null)
              for (final entry in totals.entries)
                entry.key: visibleLedgerMoney(
                  context,
                  widget.book.currency,
                  entry.value.income - entry.value.expense,
                  strings.localeName,
                ),
          },
          onSelected: (day) => widget.onDate(calendarDay(day)),
        ),
        if (result.hasError)
          LedgerResult(
            value: result,
            retry: () => ref.invalidate(request),
            builder: (_) => const SizedBox.shrink(),
          ),
        const SizedBox(height: LedgerSpace.xs),
        LedgerButton(
          label: strings.viewMonth,
          onPressed: () => widget.onDate(calendarMonth(_month)),
        ),
      ],
    );
  }

  void _step(int direction) {
    final next = DateTime(_month.year, _month.month + direction);
    if (next.year >= 1 && next.year <= 9999) setState(() => _month = next);
  }
}
