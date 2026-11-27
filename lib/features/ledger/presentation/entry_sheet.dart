import 'package:accounting/design_system/amount_keypad.dart';
import 'package:accounting/design_system/components.dart';
import 'package:accounting/design_system/ledger_dialog.dart';
import 'package:accounting/design_system/ledger_glyphs.dart';
import 'package:accounting/design_system/tokens.dart';
import 'package:accounting/features/ledger/application/entry_editor.dart';
import 'package:accounting/features/ledger/domain/ledger.dart';
import 'package:accounting/features/ledger/presentation/ledger_format.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:prism_ui/icons/glyphs.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

class EntrySheet extends ConsumerWidget {
  const EntrySheet({
    super.key,
    this.mode = EditorMode.create,
    this.id,
    this.from,
    this.to,
  });
  final String? from;
  final String? to;
  final EditorMode mode;
  final String? id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.strings;
    final provider = editorProvider((
      mode: mode,
      id: id,
      from: from,
      to: to,
      language: strings.localeName,
    ));
    return ref
        .watch(provider)
        .when(
          loading: () => _message(context, strings.pleaseWait),
          error: (_, _) => _message(
            context,
            strings.loadFailure,
            retry: () => ref.invalidate(provider),
          ),
          data: (editor) => editor == null
              ? _message(context, strings.entryMissing)
              : ListenableBuilder(
                  listenable: editor,
                  builder: (context, _) => _EditorBody(editor: editor),
                ),
        );
  }

  Widget _message(
    BuildContext context,
    String message, {
    VoidCallback? retry,
  }) => _SheetFrame(
    header: PageHeading(
      title: context.strings.quickEntry,
      action: LedgerIconButton(
        glyph: Glyphs.close,
        label: context.strings.close,
        onPressed: context.pop,
      ),
    ),
    children: [
      Text(message),
      if (retry != null)
        LedgerButton(label: context.strings.retry, onPressed: retry),
    ],
  );
}

class _EditorBody extends StatelessWidget {
  const _EditorBody({required this.editor});
  final EntryEditor editor;

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final colors = context.tones;
    final input = editor.input;
    final calculated = editor.calculated;
    final currency = editor.currency;
    final enabled = !editor.busy && !editor.stale;
    final canSave =
        enabled &&
        (editor.fixedAmounts || (calculated?.minor ?? 0) > 0) &&
        editor.account != null &&
        (editor.transfer
            ? editor.target != null
            : editor.fixedAmounts || input.categoryId.isNotEmpty);
    final maxRefund = editor.available[input.categoryId];

    return PopScope<bool>(
      canPop: !editor.busy,
      child: _SheetFrame(
        footer: Row(
          children: [
            if (editor.canContinue) ...[
              Expanded(
                child: LedgerButton(
                  label: strings.saveAndContinue,
                  onPressed: canSave
                      ? () => editor.submit(continuous: true)
                      : null,
                ),
              ),
              const SizedBox(width: LedgerSpace.xs),
            ],
            Expanded(
              child: LedgerButton(
                label: editor.busy ? strings.sendingEntry : strings.saveEntry,
                primary: true,
                glyph: Glyphs.check,
                onPressed: canSave
                    ? () async {
                        final saved = await editor.submit(continuous: false);
                        if (saved && context.mounted) context.pop(true);
                      }
                    : null,
              ),
            ),
          ],
        ),
        header: PageHeading(
          title: switch (editor.mode) {
            EditorMode.create => strings.quickEntry,
            EditorMode.edit => strings.editEntry,
            EditorMode.refund => strings.refund,
          },
          eyebrow: editor.restored
              ? strings.draftRestored
              : editor.hasSaved && !editor.hasDraft
              ? strings.entrySaved
              : null,
          action: LedgerIconButton(
            glyph: Glyphs.close,
            label: strings.close,
            onPressed: () {
              if (!editor.busy) context.pop(editor.hasSaved);
            },
          ),
        ),
        children: [
          if (editor.mode == EditorMode.create)
            LedgerSegments<TransactionKind>(
              values: [
                (TransactionKind.expense, strings.expense),
                (TransactionKind.income, strings.income),
                (TransactionKind.transfer, strings.transfer),
              ],
              value: input.kind,
              onChanged: (kind) {
                if (enabled) editor.setKind(kind);
              },
            )
          else
            Text(
              ledgerKind(strings, input.kind),
              style: LedgerType.body(colors.accent),
            ),
          const SizedBox(height: LedgerSpace.md),
          Semantics(
            label: strings.amount,
            value: input.amount,
            liveRegion: true,
            child: ExcludeSemantics(
              child: Text(
                '${currency.code == 'CNY' ? '¥' : '${currency.code} '}${input.amount}',
                key: const ValueKey('entry-expression'),
                textAlign: TextAlign.end,
                style: LedgerType.amount(
                  colors.ink,
                  size: input.amount.length > 14 ? 27 : 40,
                  emphasized: true,
                ),
              ),
            ),
          ),
          if (calculated != null && input.amount.contains(RegExp('[+−×÷]')))
            Text(
              '${strings.expressionResult}  ${ledgerMoney(currency, BigInt.from(calculated.minor), strings.localeName)}',
              textAlign: TextAlign.end,
              style: LedgerType.label(colors.muted),
            ),
          if (editor.refund && maxRefund != null)
            Text(
              '${strings.refundAvailable}  ${ledgerMoney(currency, BigInt.from(maxRefund), strings.localeName)}',
              textAlign: TextAlign.end,
              style: LedgerType.label(colors.muted),
            ),
          const SizedBox(height: LedgerSpace.sm),
          _EntrySelectors(editor: editor, enabled: enabled),
          if (editor.fixedAmounts)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: LedgerSpace.xs),
              child: Text(
                strings.keepSplits,
                style: LedgerType.label(colors.muted),
              ),
            )
          else ...[
            const SizedBox(height: LedgerSpace.sm),
            AmountKeypad(
              operators: true,
              onKey: enabled ? editor.pressKey : null,
            ),
          ],
          if (editor.stale || editor.error != null || editor.draftError)
            Padding(
              padding: const EdgeInsets.only(top: LedgerSpace.xs),
              child: Semantics(
                liveRegion: true,
                child: Text(
                  editor.stale
                      ? strings.draftStale
                      : editor.error != null
                      ? ledgerProblem(strings, editor.error!)
                      : strings.draftFailure,
                  style: LedgerType.label(colors.warm),
                ),
              ),
            ),
          if (editor.hasDraft)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: Padding(
                padding: const EdgeInsets.only(top: LedgerSpace.xs),
                child: LedgerButton(
                  label: strings.clearDraft,
                  onPressed: editor.busy
                      ? null
                      : () async {
                          if (await confirmLedgerAction(
                                context,
                                strings.clearDraftConfirm,
                                strings.clearDraft,
                              ) &&
                              context.mounted) {
                            await editor.clear();
                          }
                        },
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _EntrySelectors extends StatelessWidget {
  const _EntrySelectors({required this.editor, required this.enabled});
  final EntryEditor editor;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final input = editor.input;
    final canEditAmounts = enabled && !editor.fixedAmounts;
    return Wrap(
      spacing: LedgerSpace.xs,
      runSpacing: LedgerSpace.xs,
      children: [
        if (!editor.transfer && !editor.fixedAmounts)
          LedgerButton(
            label:
                editor.catalog.categories[input.categoryId]?.name ??
                strings.chooseCategory,
            glyph: LedgerGlyphs.bag,
            onPressed: !canEditAmounts || editor.categories.isEmpty
                ? null
                : () async {
                    final item = await selectLedgerOption(
                      context,
                      strings.chooseCategory,
                      editor.categories.map((item) => (item, item.name)),
                    );
                    if (context.mounted && item != null) {
                      editor.update(editor.input.copyWith(categoryId: item.id));
                    }
                  },
          ),
        LedgerButton(
          label: editor.account?.name ?? strings.chooseAccount,
          glyph: LedgerGlyphs.wallet,
          onPressed: !canEditAmounts || editor.refund
              ? null
              : () => _selectAccount(context),
        ),
        if (editor.transfer)
          LedgerButton(
            label: editor.target?.name ?? strings.toAccount,
            glyph: LedgerGlyphs.income,
            onPressed: canEditAmounts
                ? () => _selectAccount(context, receiving: true)
                : null,
          ),
        if (editor.mixedTransfer)
          LedgerButton(
            label: input.targetAmount.isEmpty
                ? strings.receivedAmount
                : '${editor.target!.currency.code} ${input.targetAmount}',
            onPressed: canEditAmounts
                ? () => _text(
                    context,
                    strings.receivedAmount,
                    input.targetAmount,
                    decimal: true,
                    changed: (value) =>
                        editor.input.copyWith(targetAmount: value),
                  )
                : null,
          ),
        if (editor.needsRate)
          _rateButton(
            context,
            editor.currency.code,
            input.rate,
            canEditAmounts,
            receiving: false,
          ),
        if (editor.needsTargetRate)
          _rateButton(
            context,
            editor.target!.currency.code,
            input.targetRate,
            canEditAmounts,
            receiving: true,
          ),
        LedgerButton(
          label: ledgerDate(input.date),
          glyph: LedgerGlyphs.calendar,
          onPressed: enabled
              ? () async {
                  final date = await _pickDate(context, editor.input.date);
                  if (context.mounted && date != null) {
                    editor.update(editor.input.copyWith(date: date));
                  }
                }
              : null,
        ),
        LedgerButton(
          label: input.note.trim().isEmpty
              ? strings.note
              : '${strings.note} · ${_shortNote(input.note)}',
          onPressed: enabled
              ? () => _text(
                  context,
                  strings.note,
                  input.note,
                  multiline: true,
                  changed: (value) => editor.input.copyWith(note: value),
                )
              : null,
        ),
      ],
    );
  }

  Widget _rateButton(
    BuildContext context,
    String code,
    String current,
    bool enabled, {
    required bool receiving,
  }) {
    final label =
        '${context.strings.exchangeRate} $code → ${editor.catalog.book.currency.code}';
    return LedgerButton(
      label: label,
      onPressed: enabled
          ? () => _text(
              context,
              label,
              current,
              changed: (value) => receiving
                  ? editor.input.copyWith(targetRate: value)
                  : editor.input.copyWith(rate: value),
            )
          : null,
    );
  }

  Future<void> _selectAccount(
    BuildContext context, {
    bool receiving = false,
  }) async {
    final strings = context.strings;
    final selected = await selectLedgerOption(
      context,
      receiving
          ? strings.toAccount
          : editor.transfer
          ? strings.fromAccount
          : strings.chooseAccount,
      editor.selectableAccounts
          .where(
            (account) => !receiving || account.id != editor.input.accountId,
          )
          .map(
            (account) =>
                (account, '${account.name} · ${account.currency.code}'),
          ),
    );
    if (context.mounted && selected != null) {
      editor.selectAccount(selected, receiving: receiving);
    }
  }

  Future<void> _text(
    BuildContext context,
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
      keyboard: decimal
          ? const TextInputType.numberWithOptions(decimal: true)
          : TextInputType.text,
    );
    if (context.mounted && value != null) editor.update(changed(value));
  }

  String _shortNote(String note) {
    final chars = note.trim().characters;
    return chars.length > 16 ? '${chars.take(16)}…' : chars.toString();
  }
}

Future<DateTime?> _pickDate(BuildContext context, DateTime initial) {
  final strings = context.strings;
  var input = ledgerDate(initial);
  var invalid = false;
  final local = initial.toLocal();
  return showLedgerDialog<DateTime>(
    context,
    title: strings.entryTime,
    body: (dialog) => StatefulBuilder(
      builder: (context, redraw) {
        void apply() {
          try {
            Navigator.of(dialog).pop(parseLedgerDate(input));
          } on FormatException {
            redraw(() => invalid = true);
          }
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: LedgerSpace.xs,
              runSpacing: LedgerSpace.xs,
              children: [
                LedgerButton(
                  label: strings.currentTime,
                  onPressed: () => Navigator.of(dialog).pop(DateTime.now()),
                ),
                LedgerButton(
                  label: strings.previousDay,
                  onPressed: () {
                    final now = DateTime.now();
                    Navigator.of(dialog).pop(
                      DateTime(
                        now.year,
                        now.month,
                        now.day - 1,
                        local.hour,
                        local.minute,
                      ),
                    );
                  },
                ),
              ],
            ),
            const SizedBox(height: LedgerSpace.sm),
            LedgerTextField(
              label: strings.entryTimeHint,
              initial: input,
              onChanged: (value) => input = value,
              onSubmitted: (_) => apply(),
            ),
            if (invalid)
              Text(
                strings.entryDateError,
                style: LedgerType.label(context.tones.warm),
              ),
            const SizedBox(height: LedgerSpace.sm),
            LedgerButton(label: strings.apply, primary: true, onPressed: apply),
          ],
        );
      },
    ),
  );
}

class _SheetFrame extends StatelessWidget {
  const _SheetFrame({
    required this.header,
    this.footer,
    required this.children,
  });
  final List<Widget> children;
  final Widget header;
  final Widget? footer;

  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    bottom: false,
    child: Align(
      alignment: Alignment.bottomCenter,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final height =
              (constraints.maxHeight -
                      MediaQuery.viewPaddingOf(context).top -
                      LedgerSpace.xs)
                  .clamp(0.0, constraints.maxHeight);
          return ConstrainedBox(
            constraints: BoxConstraints(maxWidth: 540, maxHeight: height),
            child: ClipRRect(
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(28),
              ),
              child: prism.Surface(
                color: context.tones.surface,
                textStyle: LedgerType.body(context.tones.ink),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(
                        LedgerSpace.lg,
                        LedgerSpace.md,
                        LedgerSpace.lg,
                        0,
                      ),
                      child: header,
                    ),
                    Flexible(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(
                          LedgerSpace.lg,
                          0,
                          LedgerSpace.lg,
                          LedgerSpace.xs,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: children,
                        ),
                      ),
                    ),
                    if (footer != null) ...[
                      const LedgerRule(),
                      Padding(
                        padding: EdgeInsets.fromLTRB(
                          LedgerSpace.lg,
                          LedgerSpace.sm,
                          LedgerSpace.lg,
                          LedgerSpace.sm +
                              MediaQuery.viewPaddingOf(context).bottom,
                        ),
                        child: footer!,
                      ),
                    ],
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
