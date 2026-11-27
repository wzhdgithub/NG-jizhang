import 'package:accounting/design_system/components.dart';
import 'package:accounting/design_system/ledger_glyphs.dart';
import 'package:accounting/design_system/tokens.dart';
import 'package:accounting/features/prototype/sample_ledger.dart';
import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';
import 'package:prism_ui/icons/glyph_icon.dart';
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
    final colors = context.tones;
    showGeneralDialog<void>(
      context: context,
      barrierLabel: context.strings.close,
      barrierDismissible: true,
      barrierColor: const Color(0x66000000),
      transitionDuration: LedgerMotion.duration(context, LedgerMotion.fast),
      transitionBuilder: (_, animation, _, child) =>
          FadeTransition(opacity: animation, child: child),
      pageBuilder: (sheetContext, _, _) => SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 340, maxHeight: 450),
            child: Padding(
              padding: const EdgeInsets.all(LedgerSpace.md),
              child: ClipRRect(
                borderRadius: LedgerSpace.panel,
                child: prism.Surface(
                  color: colors.surface,
                  textStyle: LedgerType.body(colors.ink),
                  child: ListView(
                    padding: const EdgeInsets.all(LedgerSpace.md),
                    shrinkWrap: true,
                    children: [
                      SectionHeading(title),
                      for (final (label, select) in choices) ...[
                        LedgerButton(
                          label: label,
                          onPressed: () {
                            Navigator.of(sheetContext).pop();
                            select();
                          },
                        ),
                        const SizedBox(height: LedgerSpace.xs),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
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
                  child: ListView(
                    shrinkWrap: true,
                    padding: EdgeInsets.fromLTRB(
                      LedgerSpace.lg,
                      LedgerSpace.md,
                      LedgerSpace.lg,
                      LedgerSpace.md + MediaQuery.viewPaddingOf(context).bottom,
                    ),
                    children: [
                      PageHeading(
                        title: strings.quickEntry,
                        eyebrow: strings.entryPreview,
                        action: LedgerIconButton(
                          glyph: Glyphs.close,
                          label: strings.close,
                          onPressed: context.pop,
                        ),
                      ),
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
                            _destination = SampleAccount.values.firstWhere(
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
                            child: Text(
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
                              glyph: category.glyph,
                              onPressed: () => _pick(
                                title: strings.chooseCategory,
                                choices: [
                                  for (final option in selectable)
                                    (
                                      option.label(strings),
                                      () {
                                        if (option != SampleCategory.salary) {
                                          setState(() => _category = option);
                                        }
                                      },
                                    ),
                                ],
                              ),
                            ),
                          LedgerButton(
                            label: _account.label(strings),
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
                                      () => setState(() => _account = option),
                                    ),
                              ],
                            ),
                          ),
                          if (transfer)
                            LedgerButton(
                              label: _destination.label(strings),
                              glyph: LedgerGlyphs.income,
                              onPressed: () => _pick(
                                title: strings.toAccount,
                                choices: [
                                  for (final option in SampleAccount.values)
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
                      _EntryKeypad(onKey: _key),
                      const SizedBox(height: LedgerSpace.sm),
                      LedgerButton(
                        label: strings.done,
                        primary: true,
                        glyph: Glyphs.check,
                        onPressed: hasAmount ? () => context.pop(true) : null,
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

class _EntryKeypad extends StatelessWidget {
  const _EntryKeypad({required this.onKey});
  final ValueChanged<String> onKey;

  @override
  Widget build(BuildContext context) {
    final colors = context.tones;
    const keys = [
      '1',
      '2',
      '3',
      '4',
      '5',
      '6',
      '7',
      '8',
      '9',
      '.',
      '0',
      'delete',
    ];
    return Column(
      children: [
        for (var row = 0; row < 4; row++) ...[
          if (row != 0) const SizedBox(height: LedgerSpace.xxs),
          Row(
            children: [
              for (var column = 0; column < 3; column++) ...[
                if (column > 0) const SizedBox(width: LedgerSpace.xxs),
                Expanded(
                  child: _KeyButton(
                    keyValue: keys[row * 3 + column],
                    colors: colors,
                    onKey: onKey,
                  ),
                ),
              ],
            ],
          ),
        ],
      ],
    );
  }
}

class _KeyButton extends StatelessWidget {
  const _KeyButton({
    required this.keyValue,
    required this.colors,
    required this.onKey,
  });

  final String keyValue;
  final LedgerColors colors;
  final ValueChanged<String> onKey;

  @override
  Widget build(BuildContext context) => Semantics(
    label: keyValue == 'delete' ? context.strings.deleteDigit : null,
    child: prism.PressSurface(
      fill: colors.background,
      shape: RoundedRectangleBorder(borderRadius: LedgerSpace.tile),
      minimum: const BoxConstraints(minHeight: LedgerSpace.controlHeight),
      onPressed: () => onKey(keyValue),
      child: Align(
        heightFactor: 1,
        child: keyValue == 'delete'
            ? GlyphIcon(LedgerGlyphs.delete, color: colors.ink, size: 22)
            : Text(keyValue, style: LedgerType.amount(colors.ink, size: 24)),
      ),
    ),
  );
}
