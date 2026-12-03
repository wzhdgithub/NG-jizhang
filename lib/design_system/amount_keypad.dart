import 'package:accounting/design_system/components.dart';
import 'package:accounting/design_system/ledger_glyphs.dart';
import 'package:accounting/design_system/tokens.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/glyph_icon.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

class AmountKeypad extends StatelessWidget {
  const AmountKeypad({
    super.key,
    required this.onKey,
    this.operators = false,
    this.compact = false,
  });
  final ValueChanged<String>? onKey;
  final bool operators;
  final bool compact;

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
                    compact: compact,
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

class _AmountKey extends StatefulWidget {
  const _AmountKey({
    required this.label,
    required this.onPressed,
    required this.operation,
    required this.compact,
  });
  final String label;
  final VoidCallback? onPressed;
  final bool operation;
  final bool compact;

  @override
  State<_AmountKey> createState() => _AmountKeyState();
}

class _AmountKeyState extends State<_AmountKey> {
  int? _pointer;
  Offset _down = Offset.zero;

  void _release(int pointer) {
    if (_pointer == pointer) setState(() => _pointer = null);
  }

  @override
  void didUpdateWidget(covariant _AmountKey oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.onPressed == null) _pointer = null;
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.tones;
    final label = widget.label;
    final operation = widget.operation;
    final enabled = widget.onPressed != null;
    final motion = LedgerMotion.enabled(context);
    final ink = enabled
        ? operation
              ? colors.accent
              : colors.ink
        : colors.muted;
    return Semantics(
      label: label == 'delete' ? context.strings.deleteDigit : null,
      child: Listener(
        onPointerDown: motion && enabled
            ? (event) {
                if (_pointer != null || event.buttons != kPrimaryButton) {
                  return;
                }
                setState(() {
                  _pointer = event.pointer;
                  _down = event.position;
                });
              }
            : null,
        onPointerMove: (event) {
          if ((event.position - _down).distanceSquared >
              kTouchSlop * kTouchSlop) {
            _release(event.pointer);
          }
        },
        onPointerUp: (event) => _release(event.pointer),
        onPointerCancel: (event) => _release(event.pointer),
        child: TweenAnimationBuilder<double>(
          tween: Tween(end: motion && _pointer != null ? 1 : 0),
          duration: LedgerMotion.duration(
            context,
            _pointer != null ? LedgerMotion.quick * .5 : LedgerMotion.quick,
          ),
          curve: LedgerMotion.enter,
          builder: (context, depth, child) => Transform.scale(
            scale: 1 - .045 * depth,
            transformHitTests: false,
            child: child,
          ),
          child: prism.PressSurface(
            fill: operation ? colors.highlight : colors.background,
            shape: RoundedRectangleBorder(borderRadius: LedgerSpace.tile),
            minimum: BoxConstraints(
              minHeight: widget.compact ? 44 : LedgerSpace.controlHeight,
            ),
            look: motion ? prism.PressLook.none : prism.PressLook.tint,
            onPressed: enabled
                ? () {
                    LedgerMotion.haptic(context);
                    widget.onPressed!();
                  }
                : null,
            child: Align(
              heightFactor: 1,
              child: label == 'delete'
                  ? GlyphIcon(LedgerGlyphs.delete, color: ink, size: 22)
                  : Text(
                      label,
                      style: LedgerType.amount(
                        ink,
                        size: widget.compact ? 21 : 24,
                      ),
                    ),
            ),
          ),
        ),
      ),
    );
  }
}
