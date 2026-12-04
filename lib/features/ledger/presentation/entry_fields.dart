import 'package:accounting/design_system/components.dart';
import 'package:accounting/design_system/ledger_dialog.dart';
import 'package:accounting/design_system/ledger_glyphs.dart';
import 'package:accounting/design_system/tokens.dart';
import 'package:accounting/features/ledger/application/entry_editor.dart';
import 'package:accounting/features/ledger/presentation/ledger_date_picker.dart';
import 'package:accounting/features/ledger/presentation/ledger_format.dart';
import 'package:accounting/features/security/presentation/privacy_scope.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/glyph.dart';
import 'package:prism_ui/icons/glyph_icon.dart';
import 'package:prism_ui/icons/glyphs.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

class EntryFields {
  const EntryFields(this.context, this.editor);

  final BuildContext context;
  final EntryEditor editor;

  bool get _enabled => !editor.busy && !editor.stale;
  bool get _canEditAmounts => _enabled && !editor.fixedAmounts;

  Widget get metadata => Row(
    children: [
      if (!editor.transfer) ...[
        Expanded(child: _account()),
        const SizedBox(width: LedgerSpace.xxs),
      ],
      Expanded(
        flex: 2,
        child: _EntryField(
          key: const ValueKey('date'),
          label: ledgerDate(editor.input.date),
          glyph: LedgerGlyphs.calendar,
          onPressed: !_enabled
              ? null
              : () async {
                  final value = await pickLedgerDateTime(
                    context,
                    editor.input.date,
                  );
                  if (context.mounted && value != null) {
                    editor.update(editor.input.copyWith(date: value));
                  }
                },
        ),
      ),
    ],
  );

  Widget get note {
    final strings = context.strings;
    final value = editor.input.note.trim();
    return _EntryField(
      key: const ValueKey('note'),
      label: value.isEmpty ? strings.note : value,
      glyph: LedgerGlyphs.edit,
      onPressed: !_enabled
          ? null
          : () => _text(
              strings.note,
              editor.input.note,
              multiline: true,
              changed: (value) => editor.input.copyWith(note: value),
            ),
    );
  }

  Widget get transfer {
    final strings = context.strings;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: context.tones.background,
        borderRadius: LedgerSpace.control,
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              children: [
                _account(),
                const LedgerRule(),
                _account(receiving: true),
              ],
            ),
          ),
          LedgerIconButton(
            glyph: LedgerGlyphs.transfer,
            label: strings.swapAccounts,
            quiet: true,
            onPressed: !_canEditAmounts || !editor.canSwapTransferAccounts
                ? null
                : () {
                    LedgerMotion.haptic(context);
                    editor.swapTransferAccounts();
                  },
          ),
        ],
      ),
    );
  }

  Widget _account({bool receiving = false}) {
    final strings = context.strings;
    final account = receiving ? editor.target : editor.account;
    final caption = !editor.transfer
        ? null
        : receiving
        ? strings.toAccount
        : strings.fromAccount;
    return _EntryField(
      key: ValueKey(receiving ? 'target' : 'account'),
      label: account?.name ?? strings.chooseAccount,
      caption: caption == null
          ? null
          : account == null
          ? caption
          : '$caption · ${account.currency.code}',
      glyph: receiving ? LedgerGlyphs.income : LedgerGlyphs.wallet,
      chevron: true,
      onPressed:
          !_canEditAmounts ||
              (editor.refund && editor.mode != EditorMode.capture)
          ? null
          : () => _selectAccount(receiving: receiving),
    );
  }

  Widget get rates {
    final strings = context.strings;
    final input = editor.input;
    return Column(
      children: [
        if (editor.mixedTransfer)
          _EntryField(
            key: const ValueKey('target-amount'),
            label: input.targetAmount.isEmpty
                ? strings.receivedAmount
                : AmountPrivacy.hides(context)
                ? '••••'
                : '${editor.target!.currency.code} ${input.targetAmount}',
            caption: input.targetAmount.isEmpty ? null : strings.receivedAmount,
            glyph: LedgerGlyphs.income,
            chevron: true,
            sensitive: true,
            onPressed: !_canEditAmounts
                ? null
                : () => _text(
                    strings.receivedAmount,
                    input.targetAmount,
                    decimal: true,
                    changed: (value) =>
                        editor.input.copyWith(targetAmount: value),
                  ),
          ),
        if (editor.needsRate)
          _rate(editor.currency.code, input.rate, receiving: false),
        if (editor.needsTargetRate)
          _rate(
            editor.target!.currency.code,
            input.targetRate,
            receiving: true,
          ),
      ],
    );
  }

  Widget _rate(String code, String value, {required bool receiving}) {
    final label =
        '${context.strings.exchangeRate} $code → ${editor.catalog.book.currency.code}';
    return _EntryField(
      key: ValueKey(receiving ? 'target-rate' : 'rate'),
      label: label,
      glyph: LedgerGlyphs.transfer,
      chevron: true,
      onPressed: !_canEditAmounts
          ? null
          : () => _text(
              label,
              value,
              changed: (text) => receiving
                  ? editor.input.copyWith(targetRate: text)
                  : editor.input.copyWith(rate: text),
            ),
    );
  }

  Future<void> _selectAccount({required bool receiving}) async {
    final strings = context.strings;
    final previous = receiving ? editor.input.targetId : editor.input.accountId;
    final selected = await selectLedgerOption(
      context,
      receiving
          ? strings.toAccount
          : editor.transfer
          ? strings.fromAccount
          : strings.chooseAccount,
      editor.selectableAccounts
          .where(
            (account) => receiving
                ? account.id != editor.input.accountId
                : editor.splits.isEmpty || account.currency == editor.currency,
          )
          .map(
            (account) =>
                (account, '${account.name} · ${account.currency.code}'),
          ),
      isSelected: (account) => account.id == previous,
    );
    if (context.mounted && selected != null) {
      editor.selectAccount(selected, receiving: receiving);
    }
  }

  Future<void> _text(
    String label,
    String initial, {
    required EntryInput Function(String) changed,
    bool decimal = false,
    bool multiline = false,
  }) async {
    final value = await askLedgerText(
      context,
      label,
      initial,
      multiline: multiline,
      sensitiveAmount: decimal,
      keyboard: decimal
          ? const TextInputType.numberWithOptions(decimal: true)
          : TextInputType.text,
    );
    if (context.mounted && value != null) editor.update(changed(value));
  }
}

class _EntryField extends StatelessWidget {
  const _EntryField({
    super.key,
    required this.label,
    required this.glyph,
    required this.onPressed,
    this.caption,
    this.chevron = false,
    this.sensitive = false,
  });

  final String label;
  final Glyph glyph;
  final VoidCallback? onPressed;
  final String? caption;
  final bool chevron;
  final bool sensitive;

  @override
  Widget build(BuildContext context) {
    final colors = context.tones;
    final ink = onPressed == null ? colors.muted : colors.ink;
    final text = Text(
      label,
      key: ValueKey(label),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: LedgerType.label(ink),
    );
    return prism.PressSurface(
      fill: const Color(0x00000000),
      shape: RoundedRectangleBorder(borderRadius: LedgerSpace.tile),
      minimum: BoxConstraints(
        minHeight: caption == null ? 44 : LedgerSpace.controlHeight,
      ),
      look: prism.PressLook.tint,
      padding: const EdgeInsets.symmetric(
        horizontal: LedgerSpace.xs,
        vertical: LedgerSpace.xxs,
      ),
      onPressed: onPressed,
      child: Row(
        children: [
          GlyphIcon(glyph, color: colors.muted, size: 17),
          const SizedBox(width: LedgerSpace.xxs),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (caption != null)
                  Text(
                    caption!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: LedgerType.label(colors.muted),
                  ),
                if (sensitive && AmountPrivacy.hides(context))
                  text
                else
                  LedgerMotionSwap(
                    alignment: AlignmentDirectional.centerStart,
                    child: text,
                  ),
              ],
            ),
          ),
          if (chevron && onPressed != null)
            GlyphIcon(Glyphs.chevronForward, color: colors.muted, size: 15),
        ],
      ),
    );
  }
}
