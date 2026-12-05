import 'dart:async';
import 'dart:math' as math;

import 'package:accounting/app/router/ledger_transition.dart';
import 'package:accounting/core/money/money.dart';
import 'package:accounting/design_system/amount_keypad.dart';
import 'package:accounting/design_system/components.dart';
import 'package:accounting/design_system/ledger_dialog.dart';
import 'package:accounting/design_system/ledger_glyphs.dart';
import 'package:accounting/design_system/motion_section.dart';
import 'package:accounting/design_system/tokens.dart';
import 'package:accounting/features/ledger/application/entry_editor.dart';
import 'package:accounting/features/ledger/domain/ledger.dart';
import 'package:accounting/features/ledger/presentation/entry_categories.dart';
import 'package:accounting/features/ledger/presentation/entry_fields.dart';
import 'package:accounting/features/ledger/presentation/entry_split_form.dart';
import 'package:accounting/features/ledger/presentation/extension_library_page.dart';
import 'package:accounting/features/ledger/presentation/ledger_format.dart';
import 'package:accounting/features/security/presentation/privacy_scope.dart';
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
    this.book,
    this.initialKind,
  });
  final String? from;
  final String? to;
  final String? book;
  final TransactionKind? initialKind;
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
      book: book,
      initialKind: initialKind,
      language: strings.localeName,
    ));
    final title = switch (mode) {
      EditorMode.create => strings.quickEntry,
      EditorMode.edit => strings.editEntry,
      EditorMode.copy => strings.copyEntry,
      EditorMode.refund => strings.refund,
      EditorMode.capture => strings.captureConfirm,
    };
    final state = ref.watch(provider);
    return _SheetFrame(
      compact:
          mode == EditorMode.edit ||
          mode == EditorMode.copy ||
          mode == EditorMode.refund,
      child: state.when(
        loading: () => _message(context, title, strings.pleaseWait),
        error: (_, _) => _message(
          context,
          title,
          strings.loadFailure,
          retry: () => ref.invalidate(provider),
        ),
        data: (editor) => editor == null
            ? _message(context, title, strings.entryMissing)
            : _EditorBody(key: ObjectKey(editor), editor: editor, title: title),
      ),
    );
  }

  Widget _message(
    BuildContext context,
    String title,
    String message, {
    VoidCallback? retry,
  }) => Column(
    children: [
      PageHeading(
        title: title,
        action: LedgerIconButton(
          glyph: Glyphs.close,
          label: context.strings.close,
          quiet: true,
          onPressed: context.pop,
        ),
      ),
      Expanded(
        child: Center(
          child: LedgerMotionSwap(
            child: Column(
              key: ValueKey(message),
              mainAxisSize: MainAxisSize.min,
              children: [
                Semantics(liveRegion: true, child: Text(message)),
                if (retry != null)
                  Padding(
                    padding: const EdgeInsets.only(top: LedgerSpace.xs),
                    child: LedgerButton(
                      label: context.strings.retry,
                      onPressed: retry,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    ],
  );
}

class _EditorBody extends StatefulWidget {
  const _EditorBody({super.key, required this.editor, required this.title});
  final EntryEditor editor;
  final String title;

  @override
  State<_EditorBody> createState() => _EditorBodyState();
}

class _EditorBodyState extends State<_EditorBody> {
  final _pages = PageStorageBucket();
  Timer? _feedbackTimer;
  String? _feedback;
  late TransactionKind _kind;
  bool _animateKind = false;
  bool _confirmingExit = false;
  EntryEditor get editor => widget.editor;

  @override
  void initState() {
    super.initState();
    _kind = editor.input.kind;
    editor.addListener(_update);
    if (editor.restored) {
      _feedback = 'restored';
      _expireFeedback();
    }
  }

  void _update() => setState(() {
    if (_kind != editor.input.kind) {
      _kind = editor.input.kind;
      _animateKind = true;
    }
    if (editor.hasDraft && _feedback == 'saved') _feedback = null;
  });

  void _expireFeedback() {
    _feedbackTimer?.cancel();
    _feedbackTimer = Timer(const Duration(seconds: 4), () {
      setState(() => _feedback = null);
    });
  }

  @override
  void dispose() {
    _feedbackTimer?.cancel();
    editor.removeListener(_update);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final input = editor.input;
    final enabled = !editor.busy && !editor.stale;
    final calculated = editor.fixedAmounts ? null : editor.calculated;
    final canSave =
        enabled &&
        (editor.fixedAmounts || (calculated?.minor ?? 0) > 0) &&
        editor.account != null &&
        (editor.transfer
            ? editor.target != null
            : editor.fixedAmounts || input.categoryId.isNotEmpty);
    final fields = EntryFields(context, editor);
    final problem = editor.stale
        ? strings.draftStale
        : editor.error != null
        ? ledgerProblem(strings, editor.error!)
        : editor.draftError
        ? strings.draftFailure
        : null;
    final feedback = switch (_feedback) {
      'restored' when editor.restored => strings.draftRestored,
      'saved' => strings.entrySaved,
      _ => null,
    };
    return PopScope<bool>(
      canPop: !editor.busy && !editor.draftError,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !editor.busy && editor.draftError) _confirmExit();
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: LedgerSpace.xs),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Semantics(
                        header: true,
                        child: Text(
                          widget.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: LedgerType.section(context.tones.ink),
                        ),
                      ),
                      SizedBox(
                        height:
                            MediaQuery.textScalerOf(context).scale(12) * 1.35,
                        child: LedgerMotionSwap(
                          alignment: AlignmentDirectional.centerStart,
                          child: feedback == null
                              ? const SizedBox.shrink()
                              : Semantics(
                                  key: ValueKey(feedback),
                                  liveRegion: true,
                                  child: Text(
                                    feedback,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: LedgerType.label(
                                      context.tones.muted,
                                    ),
                                  ),
                                ),
                        ),
                      ),
                    ],
                  ),
                ),
                if (editor.hasDraft)
                  LedgerIconButton(
                    glyph: LedgerGlyphs.archive,
                    label: strings.clearDraft,
                    quiet: true,
                    onPressed: editor.busy ? null : _clear,
                  ),
                LedgerIconButton(
                  glyph: Glyphs.close,
                  label: strings.close,
                  quiet: true,
                  onPressed: editor.busy
                      ? null
                      : () => Navigator.of(context).maybePop(editor.hasSaved),
                ),
              ],
            ),
          ),
          if (editor.choosesKind)
            LedgerSegments<TransactionKind>(
              values: [
                (TransactionKind.expense, strings.expense),
                (TransactionKind.income, strings.income),
                if (editor.choosesTransfer)
                  (TransactionKind.transfer, strings.transfer),
              ],
              value: input.kind,
              onChanged: enabled ? editor.setKind : null,
            )
          else
            Text(
              ledgerKind(strings, input.kind),
              style: LedgerType.label(context.tones.accent),
            ),
          const SizedBox(height: LedgerSpace.xs),
          Expanded(
            child: LayoutBuilder(
              builder: (context, bounds) {
                final footerHeight = math.max(
                  bounds.maxHeight * .55,
                  bounds.maxHeight - 100,
                );
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: PageStorage(
                        bucket: _pages,
                        child: _workspace(context, fields, enabled, calculated),
                      ),
                    ),
                    LedgerSection(
                      duration: LedgerMotion.quick,
                      child: problem == null
                          ? null
                          : LedgerReveal(
                              key: ValueKey(problem),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: LedgerSpace.xxs,
                                ),
                                child: Semantics(
                                  liveRegion: true,
                                  child: Text(
                                    problem,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: LedgerType.label(context.tones.warm),
                                  ),
                                ),
                              ),
                            ),
                    ),
                    ConstrainedBox(
                      constraints: BoxConstraints(maxHeight: footerHeight),
                      child: _footer(
                        context,
                        fields,
                        enabled,
                        canSave,
                        calculated,
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _workspace(
    BuildContext context,
    EntryFields fields,
    bool enabled,
    Money? calculated,
  ) {
    final strings = context.strings;
    final kind = editor.input.kind;
    final categories = editor.transfer || editor.fixedAmounts
        ? const <Category>[]
        : editor.categories;
    final splits = editor.splits;
    final tools = Wrap(
      spacing: LedgerSpace.xs,
      runSpacing: LedgerSpace.xxs,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (editor.canSplit && (categories.length > 1 || splits.isNotEmpty))
          Padding(
            padding: const EdgeInsets.symmetric(vertical: LedgerSpace.xxs),
            child: LedgerButton(
              label: splits.isEmpty
                  ? strings.editSplits
                  : strings.splitCount(splits.length),
              animateLabel: true,
              onPressed: enabled && (calculated?.minor ?? 0) > 0
                  ? () => editEntrySplits(context, editor)
                  : null,
            ),
          ),
        if (editor.mode == EditorMode.create)
          EntryTemplateAction(editor: editor),
      ],
    );
    final captureHelp = editor.mode == EditorMode.capture
        ? Padding(
            padding: const EdgeInsets.only(bottom: LedgerSpace.xs),
            child: Text(
              strings.captureConfirmHelp,
              style: LedgerType.label(context.tones.muted),
            ),
          )
        : null;
    final content = !editor.transfer && !editor.fixedAmounts && splits.isEmpty
        ? EntryCategories(
            catalog: editor.catalog,
            options: categories,
            selected: editor.input.categoryId,
            onChanged: enabled
                ? (id) => editor.update(editor.input.copyWith(categoryId: id))
                : null,
            tools: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [fields.rates, tools],
            ),
            leading: captureHelp,
          )
        : ListView(
            key: const PageStorageKey('entry-options'),
            primary: false,
            padding: EdgeInsets.zero,
            children: [
              ?captureHelp,
              if (editor.transfer) fields.transfer,
              if (editor.fixedAmounts)
                Text(
                  strings.keepSplits,
                  style: LedgerType.label(context.tones.muted),
                ),
              fields.rates,
              tools,
            ],
          );
    return LedgerReveal(
      key: PageStorageKey(kind),
      animate: _animateKind,
      child: content,
    );
  }

  Widget _footer(
    BuildContext context,
    EntryFields fields,
    bool enabled,
    bool canSave,
    Money? calculated,
  ) {
    final strings = context.strings;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const LedgerRule(),
        Flexible(
          child: SingleChildScrollView(
            key: const ValueKey('entry-footer-scroll'),
            primary: false,
            reverse: true,
            padding: const EdgeInsets.symmetric(vertical: LedgerSpace.xxs),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: context.tones.background,
                    borderRadius: LedgerSpace.control,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      fields.metadata,
                      const LedgerRule(),
                      Row(
                        children: [
                          Expanded(child: fields.note),
                          Expanded(
                            flex: 2,
                            child: Padding(
                              padding: const EdgeInsetsDirectional.only(
                                end: LedgerSpace.xs,
                              ),
                              child: _EntryAmount(
                                editor: editor,
                                calculated: calculated,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                if (!editor.fixedAmounts) ...[
                  const SizedBox(height: LedgerSpace.xxs),
                  RepaintBoundary(
                    child: AmountKeypad(
                      operators: true,
                      compact: true,
                      onKey: enabled ? editor.pressKey : null,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: LedgerSpace.xxs),
        Row(
          children: [
            if (editor.canContinue) ...[
              Expanded(
                child: LedgerButton(
                  label: strings.saveAndContinue,
                  padding: const EdgeInsets.all(LedgerSpace.xs),
                  onPressed: canSave ? () => _save(continuous: true) : null,
                ),
              ),
              const SizedBox(width: LedgerSpace.xs),
            ],
            Expanded(
              child: LedgerButton(
                label: editor.busy ? strings.sendingEntry : strings.saveEntry,
                padding: const EdgeInsets.all(LedgerSpace.xs),
                animateLabel: true,
                primary: true,
                onPressed: canSave ? () => _save(continuous: false) : null,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Future<void> _clear() async {
    final strings = context.strings;
    if (!await confirmLedgerAction(
          context,
          strings.clearDraftConfirm,
          strings.clearDraft,
        ) ||
        !mounted) {
      return;
    }
    await editor.clear();
    if (mounted && editor.error == null) {
      LedgerMotion.haptic(context, confirm: true);
    }
  }

  Future<void> _confirmExit() async {
    if (_confirmingExit) return;
    _confirmingExit = true;
    try {
      final strings = context.strings;
      final confirmed = await confirmLedgerAction(
        context,
        strings.draftFailure,
        strings.close,
      );
      if (confirmed && mounted) context.pop(editor.hasSaved);
    } finally {
      _confirmingExit = false;
    }
  }

  Future<void> _save({required bool continuous}) async {
    if (editor.suggestion case final suggestion?
        when suggestion.occurredAt == null) {
      final strings = context.strings;
      if (!await confirmLedgerAction(
            context,
            '${strings.captureDateUnknown}\n${ledgerDate(editor.input.date)}',
            strings.saveEntry,
          ) ||
          !mounted) {
        return;
      }
    }
    final saved = await editor.submit(continuous: continuous);
    if (!saved || !mounted) return;
    LedgerMotion.haptic(context, confirm: true);
    if (continuous) {
      setState(() => _feedback = 'saved');
      _expireFeedback();
    } else {
      context.pop(true);
    }
  }
}

class _SheetFrame extends StatelessWidget {
  const _SheetFrame({required this.child, required this.compact});

  final Widget child;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final safe = MediaQuery.viewPaddingOf(context);
    final ime = ModalRoute.of(context)?.isCurrent == true
        ? MediaQuery.viewInsetsOf(context).bottom
        : 0.0;
    return Padding(
      padding: EdgeInsets.only(
        left: safe.left,
        top: safe.top + LedgerSpace.xs,
        right: safe.right,
        bottom: ime,
      ),
      child: Align(
        alignment: Alignment.bottomCenter,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: 540,
            maxHeight: compact ? 710 : double.infinity,
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.vertical(top: LedgerSpace.panel.topLeft),
            child: prism.Surface(
              color: context.tones.surface,
              textStyle: LedgerType.body(context.tones.ink),
              child: Column(
                children: [
                  const LedgerSheetHandle(),
                  Expanded(
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(
                        LedgerSpace.md,
                        0,
                        LedgerSpace.md,
                        LedgerSpace.xxs + (ime > 0 ? 0 : safe.bottom),
                      ),
                      child: child,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _EntryAmount extends StatefulWidget {
  const _EntryAmount({required this.editor, required this.calculated});
  final EntryEditor editor;
  final Money? calculated;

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
    if (duration == Duration.zero) return;
    _roll
      ..value = _roll.isAnimating
          ? _roll.value
          : _reverse
          ? -.8
          : .8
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
    final calculated = widget.calculated;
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
    final showsCalculation = hasExpression && calculated != null;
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
                        size: 30,
                        emphasized: true,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        if (invalidAmount || showsCalculation)
          SizedBox(
            height: MediaQuery.textScalerOf(context).scale(12) * 1.35,
            child: invalidAmount
                ? Semantics(
                    liveRegion: true,
                    child: Text(
                      strings.entryAmountError,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.end,
                      style: LedgerType.label(colors.warm),
                    ),
                  )
                : LedgerMotionAmount(
                    "${strings.expressionResult}  ${visibleLedgerMoney(context, currency, BigInt.from(calculated!.minor), strings.localeName)}",
                    animate: !hidden,
                    reverse: _reverse,
                    textAlign: TextAlign.end,
                    style: LedgerType.label(colors.muted),
                  ),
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
