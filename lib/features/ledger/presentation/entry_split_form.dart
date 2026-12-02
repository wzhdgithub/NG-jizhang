import 'package:accounting/core/money/money.dart';
import 'package:accounting/design_system/components.dart';
import 'package:accounting/design_system/ledger_dialog.dart';
import 'package:accounting/design_system/tokens.dart';
import 'package:accounting/features/ledger/application/entry_editor.dart';
import 'package:accounting/features/ledger/domain/ledger.dart';
import 'package:accounting/features/ledger/presentation/ledger_format.dart';
import 'package:accounting/features/ledger/presentation/management_components.dart';
import 'package:flutter/widgets.dart';

Future<void> editEntrySplits(BuildContext context, EntryEditor editor) async {
  final strings = context.strings;
  final total = editor.calculated;
  if (total == null) return;
  final options = editor.categories;
  final rows = [
    for (final allocation in editor.splits)
      _SplitLine(
        allocation.categoryId,
        Money(total.currency, allocation.minor).toDecimal(),
      ),
    if (editor.splits.isEmpty) ...[
      _SplitLine(editor.input.categoryId, ''),
      _SplitLine('', ''),
    ],
  ];
  final list = GlobalKey<SliverAnimatedListState>();
  List<Allocation>? result;
  await showManagementForm(
    context,
    strings.editSplits,
    (dialog, redraw) {
      final parsed = rows
          .map((item) => _parseSplit(total.currency, item.amount))
          .toList();
      final allocated = parsed.fold(
        BigInt.zero,
        (sum, value) => sum + BigInt.from(value ?? 0),
      );
      Widget buildRow(
        _SplitLine row,
        Animation<double> animation, {
        bool removing = false,
      }) {
        final fields = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: LedgerButton(
                    label:
                        options
                            .where((c) => c.id == row.category)
                            .firstOrNull
                            ?.name ??
                        strings.chooseCategory,
                    animateLabel: true,
                    onPressed: removing
                        ? null
                        : () async {
                            final choice = await selectLedgerOption<String>(
                              dialog,
                              strings.chooseCategory,
                              [
                                for (final item in options)
                                  if (!rows.any(
                                    (other) =>
                                        other != row &&
                                        other.category == item.id,
                                  ))
                                    (item.id, item.name),
                              ],
                            );
                            if (dialog.mounted && choice != null) {
                              redraw(() => row.category = choice);
                            }
                          },
                  ),
                ),
                if (removing || rows.length > 2)
                  LedgerButton(
                    label: strings.splitRemove,
                    onPressed: removing
                        ? null
                        : () {
                            final index = rows.indexOf(row);
                            if (index < 0 || rows.length <= 2) return;
                            final duration = LedgerMotion.duration(
                              dialog,
                              LedgerMotion.standard,
                            );
                            redraw(() {
                              rows.removeAt(index);
                              list.currentState!.removeItem(
                                index,
                                (_, exit) =>
                                    buildRow(row, exit, removing: true),
                                duration: duration,
                              );
                            });
                          },
                  ),
              ],
            ),
            const SizedBox(height: LedgerSpace.xs),
            LedgerTextField(
              label: strings.splitAmount,
              initial: row.amount,
              sensitiveAmount: true,
              keyboard: const TextInputType.numberWithOptions(decimal: true),
              onChanged: (text) {
                if (!removing) redraw(() => row.amount = text);
              },
            ),
          ],
        );
        return SizeTransition(
          key: removing ? null : ObjectKey(row),
          alignment: Alignment.topCenter,
          sizeFactor: animation.drive(CurveTween(curve: LedgerMotion.enter)),
          child: removing
              ? ExcludeFocus(
                  child: ExcludeSemantics(child: IgnorePointer(child: fields)),
                )
              : fields,
        );
      }

      return [
        Text(strings.splitTotalHint),
        DetailValue(
          strings.splitRemainder,
          visibleLedgerMoney(
            context,
            total.currency,
            BigInt.from(total.minor) - allocated,
            strings.localeName,
          ),
          animateValue: true,
          monetary: true,
        ),
        CustomScrollView(
          shrinkWrap: true,
          primary: false,
          physics: const NeverScrollableScrollPhysics(),
          slivers: [
            SliverAnimatedList(
              key: list,
              initialItemCount: rows.length,
              findChildIndexCallback: (key) {
                final index = rows.indexOf(
                  (key as ObjectKey).value as _SplitLine,
                );
                return index < 0 ? null : index;
              },
              itemBuilder: (_, index, animation) =>
                  buildRow(rows[index], animation),
            ),
          ],
        ),
        if (rows.length < options.length)
          LedgerButton(
            label: strings.addSplit,
            onPressed: () {
              if (rows.length >= options.length) return;
              final duration = LedgerMotion.duration(
                dialog,
                LedgerMotion.standard,
              );
              redraw(() {
                rows.add(_SplitLine('', ''));
                list.currentState!.insertItem(
                  rows.length - 1,
                  duration: duration,
                );
              });
            },
          ),
        if (editor.splits.isNotEmpty)
          LedgerButton(
            label: strings.clearSplits,
            onPressed: () {
              result = [];
              Navigator.of(dialog).pop(true);
            },
          ),
      ];
    },
    () async {
      final ids = rows.map((item) => item.category).toSet();
      final amounts = rows
          .map((item) => _parseSplit(total.currency, item.amount))
          .toList();
      if (ids.length != rows.length ||
          ids.contains('') ||
          amounts.any((value) => value == null || value <= 0) ||
          amounts.fold(
                BigInt.zero,
                (sum, value) => sum + BigInt.from(value ?? 0),
              ) !=
              BigInt.from(total.minor)) {
        throw const LedgerException(LedgerError.invalidSplits);
      }
      result = [
        for (var index = 0; index < rows.length; index++)
          (categoryId: rows[index].category, minor: amounts[index]!),
      ];
    },
  );
  if (context.mounted && result != null) {
    editor.update(
      editor.input.copyWith(
        categoryId: result!.firstOrNull?.categoryId,
        splits: List.unmodifiable(result!),
      ),
    );
  }
}

int? _parseSplit(Currency currency, String text) {
  try {
    return Money.parse(currency, text.trim()).minor;
  } on FormatException {
    return null;
  } on RangeError {
    return null;
  }
}

class _SplitLine {
  _SplitLine(this.category, this.amount);
  String category;
  String amount;
}
