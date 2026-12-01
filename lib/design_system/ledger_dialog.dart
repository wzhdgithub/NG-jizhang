import 'package:accounting/design_system/components.dart';
import 'package:accounting/design_system/tokens.dart';
import 'package:accounting/features/security/presentation/privacy_scope.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

Future<T?> showLedgerDialog<T>(
  BuildContext context, {
  required String title,
  required WidgetBuilder body,
}) => showGeneralDialog<T>(
  context: context,
  barrierLabel: context.strings.close,
  barrierDismissible: true,
  barrierColor: const Color(0x66000000),
  transitionDuration: LedgerMotion.duration(context, LedgerMotion.fast),
  transitionBuilder: (_, animation, _, child) =>
      FadeTransition(opacity: animation, child: child),
  pageBuilder: (context, _, _) => SafeArea(
    child: Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        16,
        20,
        16 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: ClipRRect(
            borderRadius: LedgerSpace.panel,
            child: prism.Surface(
              color: context.tones.surface,
              textStyle: LedgerType.body(context.tones.ink),
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(LedgerSpace.md),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [SectionHeading(title), body(context)],
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  ),
);

Future<T?> selectLedgerOption<T>(
  BuildContext context,
  String title,
  Iterable<(T, String)> options,
) => showLedgerDialog<T>(
  context,
  title: title,
  body: (dialog) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final (value, label) in options)
        Padding(
          padding: const EdgeInsets.only(bottom: LedgerSpace.xs),
          child: LedgerButton(
            label: label,
            onPressed: () => Navigator.of(dialog).pop(value),
          ),
        ),
    ],
  ),
);

Future<bool> confirmLedgerAction(
  BuildContext context,
  String prompt,
  String confirm,
) async =>
    await showLedgerDialog<bool>(
      context,
      title: prompt,
      body: (dialog) => Row(
        children: [
          Expanded(
            child: LedgerButton(
              label: context.strings.cancel,
              onPressed: () => Navigator.of(dialog).pop(false),
            ),
          ),
          const SizedBox(width: LedgerSpace.xs),
          Expanded(
            child: LedgerButton(
              label: confirm,
              primary: true,
              onPressed: () => Navigator.of(dialog).pop(true),
            ),
          ),
        ],
      ),
    ) ??
    false;

class LedgerTextField extends StatefulWidget {
  const LedgerTextField({
    super.key,
    required this.label,
    required this.initial,
    required this.onChanged,
    this.keyboard = TextInputType.text,
    this.onSubmitted,
    this.multiline = false,
    this.password = false,
    this.sensitiveAmount = false,
    this.autocorrect = true,
  });

  final String label;
  final String initial;
  final ValueChanged<String> onChanged;
  final TextInputType keyboard;
  final ValueChanged<String>? onSubmitted;
  final bool multiline;
  final bool password;
  final bool sensitiveAmount;
  final bool autocorrect;

  @override
  State<LedgerTextField> createState() => _LedgerTextFieldState();
}

class _LedgerTextFieldState extends State<LedgerTextField> {
  late final _controller = TextEditingController(text: widget.initial);
  final _focus = FocusNode();

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.tones;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(widget.label, style: LedgerType.label(colors.muted)),
        const SizedBox(height: LedgerSpace.xs),
        DecoratedBox(
          decoration: BoxDecoration(
            color: colors.background,
            border: Border.all(color: colors.line),
            borderRadius: LedgerSpace.tile,
          ),
          child: Padding(
            padding: const EdgeInsets.all(LedgerSpace.sm),
            child: Semantics(
              label: widget.label,
              child: EditableText(
                controller: _controller,
                focusNode: _focus,
                style: LedgerType.body(colors.ink),
                cursorColor: colors.accent,
                backgroundCursorColor: colors.muted,
                selectionColor: colors.accent.withValues(alpha: .25),
                keyboardType: widget.keyboard,
                obscureText:
                    widget.password ||
                    (widget.sensitiveAmount && AmountPrivacy.hides(context)),
                enableSuggestions: !widget.password && widget.autocorrect,
                autocorrect: !widget.password && widget.autocorrect,
                onChanged: widget.onChanged,
                onSubmitted: widget.onSubmitted,
                maxLines: widget.multiline ? 4 : 1,
                minLines: 1,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

Future<String?> askLedgerText(
  BuildContext context,
  String label,
  String initial, {
  TextInputType keyboard = TextInputType.text,
  bool multiline = false,
  bool sensitiveAmount = false,
}) {
  var value = initial;
  return showLedgerDialog<String>(
    context,
    title: label,
    body: (dialog) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LedgerTextField(
          label: label,
          initial: initial,
          keyboard: keyboard,
          multiline: multiline,
          sensitiveAmount: sensitiveAmount,
          onChanged: (input) => value = input,
          onSubmitted: multiline
              ? null
              : (input) => Navigator.of(dialog).pop(input),
        ),
        const SizedBox(height: LedgerSpace.md),
        LedgerButton(
          label: dialog.strings.apply,
          primary: true,
          onPressed: () => Navigator.of(dialog).pop(value),
        ),
      ],
    ),
  );
}
