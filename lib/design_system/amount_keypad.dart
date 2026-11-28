import 'package:accounting/design_system/components.dart';
import 'package:accounting/design_system/ledger_glyphs.dart';
import 'package:accounting/design_system/tokens.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/glyph_icon.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

class AmountKeypad extends StatelessWidget {
  const AmountKeypad({super.key, required this.onKey, this.operators = false});
  final ValueChanged<String>? onKey;
  final bool operators;

  @override
  Widget build(BuildContext context) {
    final rows = operators
        ? const [
            ['1', '2', '3', '+'],
            ['4', '5', '6', '−'],
            ['7', '8', '9', '×'],
            ['.', '0', 'delete', '÷'],
          ]
        : const [
            ['1', '2', '3'],
            ['4', '5', '6'],
            ['7', '8', '9'],
            ['.', '0', 'delete'],
          ];
    return Column(
      children: [
        for (final (index, row) in rows.indexed) ...[
          if (index > 0) const SizedBox(height: LedgerSpace.xxs),
          Row(
            children: [
              for (final (column, label) in row.indexed) ...[
                if (column > 0) const SizedBox(width: LedgerSpace.xxs),
                Expanded(
                  child: _AmountKey(
                    label: label,
                    onPressed: onKey == null ? null : () => onKey!(label),
                    operation: operators && column == 3,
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

class _AmountKey extends StatelessWidget {
  const _AmountKey({
    required this.label,
    required this.onPressed,
    required this.operation,
  });
  final String label;
  final VoidCallback? onPressed;
  final bool operation;

  @override
  Widget build(BuildContext context) {
    final colors = context.tones;
    return Semantics(
      label: label == 'delete' ? context.strings.deleteDigit : null,
      child: prism.PressSurface(
        fill: operation ? colors.highlight : colors.background,
        shape: RoundedRectangleBorder(borderRadius: LedgerSpace.tile),
        minimum: const BoxConstraints(minHeight: LedgerSpace.controlHeight),
        onPressed: onPressed,
        child: Align(
          heightFactor: 1,
          child: label == 'delete'
              ? GlyphIcon(LedgerGlyphs.delete, color: colors.ink, size: 22)
              : Text(
                  label,
                  style: LedgerType.amount(
                    operation ? colors.accent : colors.ink,
                    size: 24,
                  ),
                ),
        ),
      ),
    );
  }
}
