import 'package:accounting/design_system/components.dart';
import 'package:accounting/design_system/ledger_dialog.dart';
import 'package:accounting/design_system/motion_section.dart';
import 'package:accounting/design_system/tokens.dart';
import 'package:accounting/features/ledger/domain/insight_models.dart';
import 'package:accounting/features/ledger/domain/ledger_management.dart';
import 'package:accounting/features/ledger/presentation/ledger_calendar_grid.dart';
import 'package:accounting/features/ledger/presentation/ledger_format.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/glyphs.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

Future<DateTime?> pickLedgerDateTime(
  BuildContext context,
  DateTime initial, {
  String? title,
}) => showLedgerDialog<DateTime>(
  context,
  title: title ?? context.strings.entryTime,
  body: (_) => _DatePicker(initial: initial, rangeMode: false),
);

Future<int?> pickLedgerClockTime(
  BuildContext context,
  int initial, {
  required String title,
}) {
  final strings = context.strings;
  var hour = initial ~/ 60;
  var minute = initial % 60;
  return showLedgerDialog<int>(
    context,
    title: title,
    body: (dialog) => Column(
      children: [
        Row(
          children: [
            Expanded(
              child: _NumberWheel(
                label: strings.hourLabel,
                first: 0,
                last: 23,
                initial: hour,
                display: _digits,
                onChanged: (value) => hour = value,
              ),
            ),
            Expanded(
              child: _NumberWheel(
                label: strings.minuteLabel,
                first: 0,
                last: 59,
                initial: minute,
                display: _digits,
                onChanged: (value) => minute = value,
              ),
            ),
          ],
        ),
        _DateActions(
          onApply: () => Navigator.of(dialog).pop(hour * 60 + minute),
        ),
      ],
    ),
  );
}

Future<DateRange?> pickLedgerRange(
  BuildContext context, {
  DateRange? initial,
}) => showLedgerDialog<DateRange>(
  context,
  title: context.strings.customRange,
  body: (_) => _DatePicker(
    initial: initial?.start ?? DateTime.now(),
    rangeMode: true,
    initialRange: initial,
  ),
);

Future<DateTime?> pickLedgerPeriod(
  BuildContext context,
  DateTime initial, {
  required bool yearly,
  String? title,
}) => showLedgerDialog<DateTime>(
  context,
  title:
      title ??
      (yearly ? context.strings.reportYear : context.strings.reportMonth),
  body: (_) => _PeriodPicker(initial: initial, yearly: yearly),
);

Future<({int? day})?> pickLedgerDayOfMonth(
  BuildContext context,
  String title,
  int? initial,
) async {
  final strings = context.strings;
  var value = initial;
  return showLedgerDialog<({int? day})>(
    context,
    title: title,
    body: (dialog) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _NumberWheel(
          label: title,
          first: 0,
          last: 31,
          initial: initial ?? 0,
          display: (i) => i == 0 ? strings.dateUnset : '$i',
          onChanged: (i) => value = i == 0 ? null : i,
        ),
        _DateActions(onApply: () => Navigator.of(dialog).pop((day: value))),
      ],
    ),
  );
}

class _DatePicker extends StatefulWidget {
  const _DatePicker({
    required this.initial,
    required this.rangeMode,
    this.initialRange,
  });
  final DateTime initial;
  final bool rangeMode;
  final DateRange? initialRange;

  @override
  State<_DatePicker> createState() => _DatePickerState();
}

class _DatePickerState extends State<_DatePicker> {
  late final _original = widget.initial.toLocal();
  late DateTime _month = DateTime(_original.year, _original.month);
  late DateTime? _start = widget.rangeMode && widget.initialRange == null
      ? null
      : calendarDay(_original).start;
  late DateTime? _end = widget.initialRange == null
      ? null
      : civilShift(widget.initialRange!.end, -1);
  late int _hour = _original.hour;
  late int _minute = _original.minute;
  bool _showTime = false;
  bool _invalidTime = false;

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final colors = context.tones;
    final start = _start;
    final end = _end;
    final date = widget.rangeMode
        ? "${start == null ? strings.rangePickStart : ledgerDay(start)}  –  ${end == null ? strings.rangePickEnd : ledgerDay(end)}"
        : ledgerDay(start!);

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
                  final period = await pickLedgerPeriod(
                    context,
                    _month,
                    yearly: false,
                  );
                  if (mounted && period != null) {
                    _moveTo(period);
                  }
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
          start: start,
          end: end,
          onSelected: _select,
        ),
        const SizedBox(height: LedgerSpace.sm),
        LedgerMotionSwap(
          child: Text(
            date,
            key: ValueKey(date),
            style: LedgerType.label(colors.muted),
            textAlign: TextAlign.center,
          ),
        ),
        if (!widget.rangeMode) ...[
          const SizedBox(height: LedgerSpace.xs),
          Wrap(
            spacing: LedgerSpace.xs,
            runSpacing: LedgerSpace.xs,
            children: [
              LedgerButton(
                label: strings.todayRange,
                onPressed: () => _jump(DateTime.now()),
              ),
              LedgerButton(
                label: strings.previousDay,
                onPressed: () => _jump(civilShift(DateTime.now(), -1)),
              ),
              LedgerButton(
                label:
                    "${strings.chooseTime} · ${_digits(_hour)}:${_digits(_minute)}",
                onPressed: () => setState(() => _showTime = !_showTime),
              ),
            ],
          ),
          LedgerSection(
            child: _showTime
                ? Row(
                    children: [
                      Expanded(
                        child: _NumberWheel(
                          label: strings.hourLabel,
                          first: 0,
                          last: 23,
                          initial: _hour,
                          display: _digits,
                          onChanged: (i) => setState(() {
                            _hour = i;
                            _invalidTime = false;
                          }),
                        ),
                      ),
                      Text(':', style: LedgerType.section(colors.ink)),
                      Expanded(
                        child: _NumberWheel(
                          label: strings.minuteLabel,
                          first: 0,
                          last: 59,
                          initial: _minute,
                          display: _digits,
                          onChanged: (i) => setState(() {
                            _minute = i;
                            _invalidTime = false;
                          }),
                        ),
                      ),
                    ],
                  )
                : null,
          ),
          LedgerStatus(
            _invalidTime ? strings.entryDateError : null,
            style: LedgerType.label(colors.warm),
          ),
        ],
        const SizedBox(height: LedgerSpace.md),
        _DateActions(
          onApply: start == null || (widget.rangeMode && end == null)
              ? null
              : _confirm,
        ),
      ],
    );
  }

  void _step(int direction) {
    final next = DateTime(_month.year, _month.month + direction);
    if (next.year >= 1 && next.year <= 9999) _moveTo(next);
  }

  void _moveTo(DateTime month) {
    if (month == _month) return;
    LedgerMotion.haptic(context);
    setState(() => _month = month);
  }

  void _select(DateTime day) => setState(() {
    _invalidTime = false;
    final first = _start;
    if (!widget.rangeMode || first == null || _end != null) {
      _start = day;
      _end = null;
    } else if (day.isBefore(first)) {
      _start = day;
      _end = first;
    } else {
      _end = day;
    }
  });

  void _jump(DateTime day) {
    final date = calendarDay(day).start;
    _select(date);
    _moveTo(DateTime(date.year, date.month));
  }

  void _confirm() {
    final date = _start!;
    if (widget.rangeMode) {
      Navigator.of(context)
          .pop<DateRange>((start: date, end: civilShift(_end!, 1)));
      return;
    }
    if (sameCalendarDate(date, _original) &&
        _hour == _original.hour &&
        _minute == _original.minute) {
      Navigator.of(context).pop(widget.initial);
      return;
    }
    final result = DateTime(date.year, date.month, date.day, _hour, _minute);
    if (!sameCalendarDate(date, result) ||
        result.hour != _hour ||
        result.minute != _minute) {
      setState(() => _invalidTime = true);
      return;
    }
    Navigator.of(context).pop(result);
  }
}

class _PeriodPicker extends StatefulWidget {
  const _PeriodPicker({required this.initial, required this.yearly});
  final DateTime initial;
  final bool yearly;

  @override
  State<_PeriodPicker> createState() => _PeriodPickerState();
}

class _PeriodPickerState extends State<_PeriodPicker> {
  late int _year = widget.initial.year.clamp(1, 9999);
  late int _month = widget.initial.month;

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _NumberWheel(
          label: strings.reportYear,
          first: 1,
          last: 9999,
          initial: _year,
          display: (year) => '$year',
          onChanged: (value) => setState(() => _year = value),
        ),
        if (!widget.yearly) ...[
          const SizedBox(height: LedgerSpace.xs),
          for (var row = 0; row < 3; row++)
            Padding(
              padding: const EdgeInsets.only(bottom: LedgerSpace.xxs),
              child: Row(
                children: [
                  for (var column = 0; column < 4; column++)
                    Expanded(child: _monthButton(row * 4 + column + 1)),
                ],
              ),
            ),
        ],
        const SizedBox(height: LedgerSpace.sm),
        _DateActions(
          onApply: () =>
              Navigator.of(context)
                  .pop(DateTime(_year, widget.yearly ? 1 : _month)),
        ),
      ],
    );
  }

  Widget _monthButton(int month) {
    final selected = month == _month;
    final colors = context.tones;
    final label = context.strings.calendarMonthNumber(month);
    return Semantics(
      label: label,
      selected: selected,
      child: prism.PressSurface(
        fill: selected ? colors.highlight : colors.surface,
        shape: RoundedRectangleBorder(borderRadius: LedgerSpace.tile),
        minimum: const BoxConstraints(minHeight: LedgerSpace.controlHeight),
        onPressed: () => setState(() => _month = month),
        child: Center(
          child: Text(
            label,
            style: LedgerType.body(selected ? colors.highlightInk : colors.ink),
          ),
        ),
      ),
    );
  }
}

class _NumberWheel extends StatefulWidget {
  const _NumberWheel({
    required this.label,
    required this.first,
    required this.last,
    required this.initial,
    required this.display,
    required this.onChanged,
  });
  final String label;
  final int first;
  final int last;
  final int initial;
  final String Function(int) display;
  final ValueChanged<int> onChanged;

  @override
  State<_NumberWheel> createState() => _NumberWheelState();
}

class _NumberWheelState extends State<_NumberWheel> {
  late int _selected = widget.initial;
  late final _controller = FixedExtentScrollController(
    initialItem: _selected - widget.first,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.tones;
    final extent = (MediaQuery.textScalerOf(context).scale(18) + 24).clamp(
      40.0,
      66.0,
    );
    return Column(
      children: [
        Text(widget.label, style: LedgerType.label(colors.muted)),
        SizedBox(
          height: extent * 3,
          child: ListWheelScrollView.useDelegate(
            controller: _controller,
            physics: const FixedExtentScrollPhysics(),
            itemExtent: extent,
            onSelectedItemChanged: (index) {
              setState(() => _selected = widget.first + index);
              widget.onChanged(_selected);
            },
            childDelegate: ListWheelChildBuilderDelegate(
              childCount: widget.last - widget.first + 1,
              builder: (context, index) {
                final value = widget.first + index;
                final selected = _selected == value;
                final text = widget.display(value);
                return Semantics(
                  label: "${widget.label} $text",
                  selected: selected,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () {
                      final duration = LedgerMotion.duration(
                        context,
                        LedgerMotion.quick,
                      );
                      if (duration == Duration.zero) {
                        _controller.jumpToItem(index);
                      } else {
                        _controller.animateToItem(
                          index,
                          duration: duration,
                          curve: LedgerMotion.enter,
                        );
                      }
                    },
                    child: Center(
                      child: AnimatedDefaultTextStyle(
                        duration: LedgerMotion.duration(
                          context,
                          LedgerMotion.quick,
                        ),
                        curve: LedgerMotion.enter,
                        style: LedgerType.amount(
                          selected ? colors.ink : colors.muted,
                          size: 18,
                        ),
                        child: Text(text),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}

class _DateActions extends StatelessWidget {
  const _DateActions({required this.onApply});
  final VoidCallback? onApply;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: LedgerButton(
          label: context.strings.cancel,
          onPressed: Navigator.of(context).pop,
        ),
      ),
      const SizedBox(width: LedgerSpace.xs),
      Expanded(
        child: LedgerButton(
          label: context.strings.apply,
          onPressed: onApply,
          primary: true,
        ),
      ),
    ],
  );
}

String ledgerMonthLabel(DateTime date) =>
    ledgerDay(date).split('-').take(2).join('-');
String _digits(int value) => value.toString().padLeft(2, '0');
