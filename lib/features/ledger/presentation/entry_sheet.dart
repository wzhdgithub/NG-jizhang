import 'package:accounting/app/router/ledger_transition.dart';
import 'package:accounting/design_system/amount_keypad.dart';
import 'package:accounting/design_system/components.dart';
import 'package:accounting/design_system/ledger_dialog.dart';
import 'package:accounting/design_system/ledger_glyphs.dart';
import 'package:accounting/design_system/motion_section.dart';
import 'package:accounting/design_system/tokens.dart';
import 'package:accounting/features/ledger/application/entry_editor.dart';
import 'package:accounting/features/ledger/domain/ledger.dart';
import 'package:accounting/features/ledger/presentation/entry_categories.dart';
import 'package:accounting/features/ledger/presentation/entry_split_form.dart';
import 'package:accounting/features/ledger/presentation/extension_library_page.dart';
import 'package:accounting/features/ledger/presentation/ledger_date_picker.dart';
import 'package:accounting/features/ledger/presentation/ledger_format.dart';
import 'package:flutter/widgets.dart';
import 'package:accounting/features/security/presentation/privacy_scope.dart';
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
    final state = ref.watch(provider);
    return LedgerMotionSwap(
      alignment: Alignment.bottomCenter,
      offset: const Offset(0, .018),
      child: state.when(
        loading: () => _message(
          context,
          strings.pleaseWait,
          key: const ValueKey('loading'),
        ),
        error: (_, _) => _message(
          context,
          strings.loadFailure,
          key: const ValueKey('failure'),
          retry: () => ref.invalidate(provider),
        ),
        data: (editor) => editor == null
            ? _message(
                context,
                strings.entryMissing,
                key: const ValueKey('missing'),
              )
            : ListenableBuilder(
                key: ObjectKey(editor),
                listenable: editor,
                builder: (context, _) => _EditorBody(editor: editor),
              ),
      ),
    );
  }

  Widget _message(
    BuildContext context,
    String message, {
    required Key key,
    VoidCallback? retry,
  }) => _SheetFrame(
    key: key,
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
    final input = editor.input;
    final enabled = !editor.busy && !editor.stale;
    final canSave =
        enabled &&
        (editor.fixedAmounts || (editor.calculated?.minor ?? 0) > 0) &&
        editor.account != null &&
        (editor.transfer
            ? editor.target != null
            : editor.fixedAmounts || input.categoryId.isNotEmpty);
    final safe = MediaQuery.viewPaddingOf(context);
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final availableHeight =
        MediaQuery.sizeOf(context).height - safe.top - safe.bottom - keyboard;
    final pinActions = availableHeight >= 400;
    final pinKeypad =
        availableHeight >= 610 &&
        MediaQuery.textScalerOf(context).scale(16) <= 21;
    final rateFields = editor.needsRate || editor.mixedTransfer;
    final pinSelectors = pinKeypad && !rateFields && availableHeight >= 650;
    final selectors = _EntrySelectors(
      editor: editor,
      enabled: enabled,
      sheetContext: context,
    );
    final amount = _EntryAmount(editor: editor);
    final keypad = AmountKeypad(
      operators: true,
      onKey: enabled ? editor.pressKey : null,
    );
    final problem = editor.stale
        ? strings.draftStale
        : editor.error != null
        ? ledgerProblem(strings, editor.error!)
        : editor.draftError
        ? strings.draftFailure
        : null;
    final actions = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LedgerSection(
          duration: LedgerMotion.quick,
          child: LedgerMotionSwap(
            child: problem == null
                ? const SizedBox.shrink()
                : _EntryProblem(problem, key: ValueKey(problem)),
          ),
        ),
        Row(
          children: [
            if (editor.canContinue) ...[
              Expanded(
                child: LedgerButton(
                  label: strings.saveAndContinue,
                  onPressed: canSave
                      ? () => _save(context, continuous: true)
                      : null,
                ),
              ),
              const SizedBox(width: LedgerSpace.xs),
            ],
            Expanded(
              child: LedgerButton(
                label: editor.busy ? strings.sendingEntry : strings.saveEntry,
                animateLabel: true,
                primary: true,
                glyph: Glyphs.check,
                onPressed: canSave
                    ? () => _save(context, continuous: false)
                    : null,
              ),
            ),
          ],
        ),
      ],
    );
    return PopScope<bool>(
      canPop: !editor.busy,
      child: _SheetFrame(
        fullHeight: editor.choosesKind,
        header: PageHeading(
          compact: true,
          title: switch (editor.mode) {
            EditorMode.create => strings.quickEntry,
            EditorMode.edit => strings.editEntry,
            EditorMode.refund => strings.refund,
            EditorMode.capture => strings.captureConfirm,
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
        footer: !pinActions
            ? null
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (pinSelectors) ...[
                    selectors,
                    const SizedBox(height: LedgerSpace.xs),
                  ],
                  if (pinKeypad) ...[
                    amount,
                    if (!editor.fixedAmounts) ...[
                      const SizedBox(height: LedgerSpace.xs),
                      keypad,
                    ],
                    const SizedBox(height: LedgerSpace.xs),
                  ],
                  actions,
                ],
              ),
        children: [
          if (editor.mode == EditorMode.capture)
            Padding(
              padding: const EdgeInsets.only(bottom: LedgerSpace.sm),
              child: Text(
                strings.captureConfirmHelp,
                style: LedgerType.label(context.tones.muted),
              ),
            ),
          if (editor.choosesKind)
            LedgerSegments<TransactionKind>(
              values: [
                (TransactionKind.expense, strings.expense),
                (TransactionKind.income, strings.income),
                if (editor.mode == EditorMode.create)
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
              style: LedgerType.body(context.tones.accent),
            ),
          if (!pinKeypad) ...[
            const SizedBox(height: LedgerSpace.xs),
            amount,
            if (!editor.fixedAmounts) ...[
              const SizedBox(height: LedgerSpace.xs),
              keypad,
            ],
            const SizedBox(height: LedgerSpace.sm),
          ],
          if (!pinActions) ...[actions, const SizedBox(height: LedgerSpace.sm)],
          if (!pinSelectors && !pinKeypad) selectors,
          if (editor.mode == EditorMode.create)
            EntryTemplateAction(editor: editor),
          LedgerSection(
            child: LedgerMotionSwap(
              offset: const Offset(0, .025),
              child:
                  !editor.transfer &&
                      !editor.fixedAmounts &&
                      editor.splits.isEmpty
                  ? Padding(
                      key: ValueKey(input.kind),
                      padding: const EdgeInsets.only(top: LedgerSpace.sm),
                      child: EntryCategories(
                        catalog: editor.catalog,
                        options: editor.categories,
                        selected: input.categoryId,
                        onChanged: enabled
                            ? (id) => editor.update(
                                editor.input.copyWith(categoryId: id),
                              )
                            : null,
                      ),
                    )
                  : const SizedBox.shrink(),
            ),
          ),
          if (editor.fixedAmounts)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: LedgerSpace.xs),
              child: Text(
                strings.keepSplits,
                style: LedgerType.label(context.tones.muted),
              ),
            ),
          if (editor.canSplit &&
              (editor.categories.length > 1 || editor.splits.isNotEmpty))
            Padding(
              padding: const EdgeInsets.only(top: LedgerSpace.xs),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: LedgerButton(
                  label: editor.splits.isEmpty
                      ? strings.editSplits
                      : strings.splitCount(editor.splits.length),
                  animateLabel: true,
                  onPressed: enabled && (editor.calculated?.minor ?? 0) > 0
                      ? () => editEntrySplits(context, editor)
                      : null,
                ),
              ),
            ),
          LedgerSection(
            duration: LedgerMotion.quick,
            child: editor.hasDraft
                ? Align(
                    alignment: AlignmentDirectional.centerStart,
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
                                if (context.mounted && editor.error == null) {
                                  LedgerMotion.haptic(context, confirm: true);
                                }
                              }
                            },
                    ),
                  )
                : const SizedBox.shrink(),
          ),
          if (!pinSelectors && pinKeypad) ...[
            const SizedBox(height: LedgerSpace.sm),
            selectors,
          ],
        ],
      ),
    );
  }

  Future<void> _save(BuildContext context, {required bool continuous}) async {
    final saved = await editor.submit(continuous: continuous);
    if (!saved || !context.mounted) return;
    LedgerMotion.haptic(context, confirm: true);
    if (!continuous) context.pop(true);
  }
}

class _EntryProblem extends StatelessWidget {
  const _EntryProblem(this.message, {super.key});
  final String message;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: LedgerSpace.xs),
    child: Semantics(
      liveRegion: true,
      child: Text(message, style: LedgerType.label(context.tones.warm)),
    ),
  );
}

class _EntryAmount extends StatefulWidget {
  const _EntryAmount({required this.editor});
  final EntryEditor editor;

  @override
  State<_EntryAmount> createState() => _EntryAmountState();
}

class _EntryAmountState extends State<_EntryAmount>
    with SingleTickerProviderStateMixin {
  late final _roll = AnimationController.unbounded(vsync: this);
  late String _expression = widget.editor.input.amount;
  bool _reverse = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!LedgerMotion.enabled(context) || AmountPrivacy.hides(context)) {
      _roll.value = 0;
    }
  }

  @override
  void didUpdateWidget(covariant _EntryAmount oldWidget) {
    super.didUpdateWidget(oldWidget);
    final expression = widget.editor.input.amount;
    if (expression == _expression) return;
    _reverse = expression.length < _expression.length;
    _expression = expression;
    if (AmountPrivacy.hides(context)) return;
    final duration = LedgerMotion.duration(context, LedgerMotion.quick);
    if (duration == Duration.zero || _roll.isAnimating) return;
    _roll
      ..value = _reverse ? -1 : 1
      ..animateTo(0, duration: duration, curve: LedgerMotion.enter);
  }

  @override
  void dispose() {
    _roll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final editor = widget.editor;
    final input = editor.input;
    final strings = context.strings;
    final colors = context.tones;
    final calculated = editor.calculated;
    final maxRefund = editor.available[input.categoryId];
    final hidden = AmountPrivacy.hides(context);
    final currency = editor.currency;
    final hasExpression = input.amount.contains(RegExp('[+−×÷]'));
    final unfinished = RegExp(r'[+−×÷.]$').hasMatch(input.amount);
    final invalidAmount =
        !editor.fixedAmounts &&
        !unfinished &&
        input.amount.isNotEmpty &&
        (calculated == null || (hasExpression && calculated.minor <= 0));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          label: strings.amount,
          value: hidden ? '••••' : input.amount,
          liveRegion: true,
          child: ExcludeSemantics(
            child: Align(
              alignment: AlignmentDirectional.centerEnd,
              child: SingleChildScrollView(
                reverse: true,
                scrollDirection: Axis.horizontal,
                child: ClipRect(
                  child: AnimatedBuilder(
                    animation: _roll,
                    builder: (context, child) => Transform.translate(
                      offset: Offset(0, hidden ? 0 : _roll.value * 5),
                      transformHitTests: false,
                      child: child,
                    ),
                    child: Text(
                      hidden
                          ? '••••'
                          : "${currency.code == 'CNY' ? '¥' : '${currency.code} '}${input.amount}",
                      key: const ValueKey('entry-expression'),
                      textAlign: TextAlign.end,
                      style: LedgerType.amount(
                        colors.ink,
                        size: input.amount.length > 14 ? 22 : 32,
                        emphasized: true,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        LedgerSection(
          duration: LedgerMotion.quick,
          child: invalidAmount
              ? Semantics(
                  liveRegion: true,
                  child: Text(
                    strings.entryAmountError,
                    textAlign: TextAlign.end,
                    style: LedgerType.label(colors.warm),
                  ),
                )
              : calculated != null && hasExpression
              ? LedgerMotionAmount(
                  "${strings.expressionResult}  ${visibleLedgerMoney(context, currency, BigInt.from(calculated.minor), strings.localeName)}",
                  animate: !hidden,
                  reverse: _reverse,
                  textAlign: TextAlign.end,
                  style: LedgerType.label(colors.muted),
                )
              : const SizedBox.shrink(),
        ),
        if (editor.refund && maxRefund != null)
          Text(
            "${strings.refundAvailable}  ${visibleLedgerMoney(context, currency, BigInt.from(maxRefund), strings.localeName)}",
            textAlign: TextAlign.end,
            style: LedgerType.label(colors.muted),
          ),
      ],
    );
  }
}

class _EntrySelectors extends StatelessWidget {
  const _EntrySelectors({
    required this.editor,
    required this.enabled,
    required this.sheetContext,
  });
  final EntryEditor editor;
  final bool enabled;
  // The selectors move into the scroll area when the IME reduces the viewport.
  // Modal results belong to the editor that stays mounted across that move.
  final BuildContext sheetContext;

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final input = editor.input;
    final canEditAmounts = enabled && !editor.fixedAmounts;
    return LedgerSection(
      child: Wrap(
        spacing: LedgerSpace.xs,
        runSpacing: LedgerSpace.xs,
        children: [
          LedgerButton(
            key: const ValueKey('account'),
            label: editor.account?.name ?? strings.chooseAccount,
            animateLabel: true,
            glyph: LedgerGlyphs.wallet,
            onPressed: !canEditAmounts || editor.refund
                ? null
                : () => _selectAccount,
          ),
          if (editor.transfer)
            LedgerButton(
              key: const ValueKey('target'),
              label: editor.target?.name ?? strings.toAccount,
              animateLabel: true,
              glyph: LedgerGlyphs.income,
              onPressed: canEditAmounts
                  ? () => _selectAccount(receiving: true)
                  : null,
            ),
          if (editor.mixedTransfer)
            LedgerButton(
              key: const ValueKey('target-amount'),
              label: input.targetAmount.isEmpty
                  ? strings.receivedAmount
                  : AmountPrivacy.hides(context)
                  ? '••••'
                  : '${editor.target!.currency.code} ${input.targetAmount}',
              onPressed: canEditAmounts
                  ? () => _text(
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
            key: const ValueKey('date'),
            label: ledgerDate(input.date),
            animateLabel: true,
            glyph: LedgerGlyphs.calendar,
            onPressed: enabled
                ? () async {
                    final date = await pickLedgerDateTime(
                      sheetContext,
                      editor.input.date,
                    );
                    if (sheetContext.mounted && date != null) {
                      editor.update(editor.input.copyWith(date: date));
                    }
                  }
                : null,
          ),
          LedgerButton(
            key: const ValueKey('note'),
            label: input.note.trim().isEmpty
                ? strings.note
                : '${strings.note} · ${_shortNote(input.note)}',
            animateLabel: true,
            onPressed: enabled
                ? () => _text(
                    strings.note,
                    input.note,
                    multiline: true,
                    changed: (value) => editor.input.copyWith(note: value),
                  )
                : null,
          ),
        ],
      ),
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
      key: ValueKey(receiving ? 'target-rate' : 'rate'),
      label: label,
      onPressed: enabled
          ? () => _text(
              label,
              current,
              changed: (value) => receiving
                  ? editor.input.copyWith(targetRate: value)
                  : editor.input.copyWith(rate: value),
            )
          : null,
    );
  }

  Future<void> _selectAccount({bool receiving = false}) async {
    final strings = sheetContext.strings;
    final previous = receiving ? editor.input.targetId : editor.input.accountId;
    final selected = await selectLedgerOption(
      sheetContext,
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
    if (sheetContext.mounted && selected != null) {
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
      sheetContext,
      label,
      initial,
      multiline: multiline,
      sensitiveAmount: decimal,
      keyboard: decimal
          ? const TextInputType.numberWithOptions(decimal: true)
          : TextInputType.text,
    );
    if (sheetContext.mounted && value != null) editor.update(changed(value));
  }

  String _shortNote(String note) {
    final chars = note.trim().characters;
    return chars.length > 16 ? '${chars.take(16)}…' : chars.toString();
  }
}

class _SheetFrame extends StatelessWidget {
  const _SheetFrame({
    super.key,
    required this.header,
    this.footer,
    required this.children,
    this.fullHeight = false,
  });
  final bool fullHeight;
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
                  mainAxisSize: fullHeight
                      ? MainAxisSize.max
                      : MainAxisSize.min,
                  children: [
                    const LedgerSheetHandle(),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(
                        LedgerSpace.lg,
                        0,
                        LedgerSpace.lg,
                        0,
                      ),
                      child: header,
                    ),
                    Flexible(
                      fit: fullHeight ? FlexFit.tight : FlexFit.loose,
                      child: SingleChildScrollView(
                        padding: EdgeInsets.fromLTRB(
                          LedgerSpace.lg,
                          0,
                          LedgerSpace.lg,
                          LedgerSpace.xs +
                              (footer == null
                                  ? MediaQuery.viewPaddingOf(context).bottom
                                  : 0),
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
