import 'package:accounting/app/router/ledger_transition.dart';
import 'package:accounting/design_system/amount_keypad.dart';
import 'package:accounting/design_system/components.dart';
import 'package:accounting/design_system/ledger_dialog.dart';
import 'package:accounting/design_system/ledger_glyphs.dart';
import 'package:accounting/design_system/tokens.dart';
import 'package:accounting/features/prototype/sample_ledger.dart';
import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';
import 'package:prism_ui/icons/glyphs.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

enum _EntryKind { expense, income, transfer }

class QuickEntryPage extends StatefulWidget {
  const QuickEntryPage({super.key});

  @override
  State<QuickEntryPage> createState() => _QuickEntryPageState();
}

class _QuickEntryPageState extends State<QuickEntryPage> {
  _EntryKind _kind = _EntryKind.expense;
  SampleCategory _category = SampleCategory.food;
  SampleAccount _account = SampleAccount.wechat;
  SampleAccount _destination = SampleAccount.bank;
  String _amount = '0';

  void _key(String key) {
    final parts = _amount.split('.');
    if (key == 'delete') {
      setState(
        () => _amount = _amount.length <= 1
            ? '0'
            : _amount.substring(0, _amount.length - 1),
      );
    } else if (key == '.') {
      if (parts.length == 1) setState(() => _amount += '.');
    } else if ((parts.length == 1 && parts.first.length < 7) ||
        (parts.length == 2 && parts.last.length < 2)) {
      setState(() => _amount = _amount == '0' ? key : _amount + key);
    }
  }

  void _pick({
    required String title,
    required List<(String, VoidCallback)> choices,
  }) {
    showLedgerDialog<void>(
      context,
      title: title,
      body: (dialog) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (label, select) in choices)
            Padding(
              padding: const EdgeInsets.only(bottom: LedgerSpace.xs),
              child: LedgerButton(
                label: label,
                onPressed: () {
                  LedgerMotion.haptic(context);
                  Navigator.of(dialog).pop();
                  select();
                },
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final colors = context.tones;
    final transfer = _kind == _EntryKind.transfer;
    final category = _kind == _EntryKind.income
        ? SampleCategory.salary
        : _category;
    final selectable = SampleCategory.values.where(
      (value) =>
          (value == SampleCategory.salary) == (_kind == _EntryKind.income),
    );
    final hasAmount = _amount.codeUnits.any(
      (character) => character >= 49 && character <= 57,
    );

    return SafeArea(
      top: false,
      bottom: false,
      child: Align(
        alignment: Alignment.bottomCenter,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final maxHeight =
                constraints.maxHeight -
                MediaQuery.viewPaddingOf(context).top -
                LedgerSpace.sm;
            return ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: 540,
                maxHeight: maxHeight.clamp(0, constraints.maxHeight),
              ),
              child: ClipRRect(
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(28),
                ),
                child: prism.Surface(
                  color: colors.surface,
                  textStyle: LedgerType.body(colors.ink),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const LedgerSheetHandle(),
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: LedgerSpace.md,
                        ),
                        child: PageHeading(
                          title: strings.quickEntry,
                          eyebrow: strings.entryPreview,
                          action: LedgerIconButton(
                            glyph: Glyphs.close,
                            label: strings.close,
                            onPressed: context.pop,
                          ),
                        ),
                      ),
                      Flexible(
                        child: ListView(
                          shrinkWrap: true,
                          padding: EdgeInsets.fromLTRB(
                            LedgerSpace.md,
                            LedgerSpace.xs,
                            LedgerSpace.md,
                            LedgerSpace.md +
                                MediaQuery.viewPaddingOf(context).bottom,
                          ),
                          children: [
                            LedgerSegments<_EntryKind>(
                              values: [
                                (_EntryKind.expense, strings.expense),
                                (_EntryKind.income, strings.income),
                                (_EntryKind.transfer, strings.transfer),
                              ],
                              value: _kind,
                              onChanged: (kind) => setState(() {
                                _kind = kind;
                                if (_account == _destination) {
                                  _destination = SampleAccount.values
                                      .firstWhere(
                                        (account) => account != _account,
                                      );
                                }
                              }),
                            ),
                            const SizedBox(height: LedgerSpace.md),
                            Align(
                              alignment: AlignmentDirectional.centerEnd,
                              child: Semantics(
                                label: strings.amount,
                                value: _amount,
                                liveRegion: true,
                                child: ExcludeSemantics(
                                  child: LedgerMotionAmount(
                                    '¥$_amount',
                                    style: LedgerType.amount(
                                      colors.ink,
                                      size: 42,
                                      emphasized: true,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: LedgerSpace.sm),
                            const LedgerRule(),
                            Wrap(
                              spacing: LedgerSpace.xs,
                              runSpacing: LedgerSpace.xs,
                              children: [
                                if (!transfer)
                                  LedgerButton(
                                    label: category.label(strings),
                                    animateLabel: true,
                                    glyph: category.glyph,
                                    onPressed: () => _pick(
                                      title: strings.chooseCategory,
                                      choices: [
                                        for (final option in selectable)
                                          (
                                            option.label(strings),
                                            () {
                                              if (option !=
                                                  SampleCategory.salary) {
                                                setState(
                                                  () => _category = option,
                                                );
                                              }
                                            },
                                          ),
                                      ],
                                    ),
                                  ),
                                LedgerButton(
                                  label: _account.label(strings),
                                  animateLabel: true,
                                  glyph: LedgerGlyphs.wallet,
                                  onPressed: () => _pick(
                                    title: transfer
                                        ? strings.fromAccount
                                        : strings.chooseAccount,
                                    choices: [
                                      for (final option in SampleAccount.values)
                                        if (!transfer || option != _destination)
                                          (
                                            option.label(strings),
                                            () => setState(
                                              () => _account = option,
                                            ),
                                          ),
                                    ],
                                  ),
                                ),
                                if (transfer)
                                  LedgerButton(
                                    label: _destination.label(strings),
                                    animateLabel: true,
                                    glyph: LedgerGlyphs.income,
                                    onPressed: () => _pick(
                                      title: strings.toAccount,
                                      choices: [
                                        for (final option
                                            in SampleAccount.values)
                                          if (option != _account)
                                            (
                                              option.label(strings),
                                              () => setState(
                                                () => _destination = option,
                                              ),
                                            ),
                                      ],
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(height: LedgerSpace.sm),
                            AmountKeypad(onKey: _key),
                            const SizedBox(height: LedgerSpace.sm),
                            LedgerButton(
                              label: strings.done,
                              primary: true,
                              glyph: Glyphs.check,
                              onPressed: hasAmount
                                  ? () => context.pop(true)
                                  : null,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
