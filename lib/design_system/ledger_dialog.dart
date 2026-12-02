import 'package:accounting/app/router/ledger_transition.dart';
import 'package:accounting/design_system/components.dart';
import 'package:accounting/design_system/tokens.dart';
import 'package:accounting/features/security/presentation/privacy_scope.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart' as prism;
import 'package:prism_ui/icons/glyphs.dart';
import 'package:prism_ui/icons/glyph_icon.dart';

Future<T?> showLedgerDialog<T>(
  BuildContext context, {
  required String title,
  required WidgetBuilder body,
}) => showGeneralDialog<T>(
  context: context,
  barrierLabel: context.strings.close,
  barrierDismissible: true,
  barrierColor: const Color(0x66000000),
  transitionDuration: LedgerMotion.duration(context, LedgerMotion.standard),
  transitionBuilder: (_, animation, secondary, child) => LedgerTransition(
    animation: animation,
    secondaryAnimation: secondary,
    dialog: true,
    child: child,
  ),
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
  Iterable<(T, String)> options, {
  bool Function(T)? isSelected,
}) => showLedgerDialog<T>(
  context,
  title: title,
  body: (dialog) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final (index, (value, label)) in options.indexed) ...[
        if (index > 0) const LedgerRule(),
        prism.PressSurface(
          fill: isSelected?.call(value) == true
              ? dialog.tones.highlight
              : const Color(0x00000000),
          selected: isSelected?.call(value) ?? false,
          shape: RoundedRectangleBorder(borderRadius: LedgerSpace.tile),
          minimum: const BoxConstraints(minHeight: LedgerSpace.controlHeight),
          padding: const EdgeInsets.symmetric(
            horizontal: LedgerSpace.sm,
            vertical: LedgerSpace.xs,
          ),
          onPressed: () {
            LedgerMotion.haptic(dialog);
            Navigator.of(dialog).pop(value);
          },
          child: Row(
            children: [
              Expanded(child: Text(label)),
              if (isSelected?.call(value) == true)
                GlyphIcon(Glyphs.check, size: 18, color: dialog.tones.accent),
            ],
          ),
        ),
      ],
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
    this.autofocus = false,
    this.showLabel = true,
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
  final bool autofocus;
  final bool showLabel;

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
    final obscured =
        widget.password ||
        (widget.sensitiveAmount && AmountPrivacy.hides(context));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.showLabel) ...[
          Text(widget.label, style: LedgerType.label(colors.muted)),
          const SizedBox(height: LedgerSpace.xs),
        ],
        ListenableBuilder(
          listenable: _focus,
          builder: (context, child) => AnimatedContainer(
            duration: LedgerMotion.duration(context, LedgerMotion.quick),
            curve: LedgerMotion.enter,
            decoration: BoxDecoration(
              color: colors.background,
              border: Border.all(
                color: _focus.hasFocus ? colors.accent : colors.line,
              ),
              borderRadius: LedgerSpace.tile,
            ),
            child: child,
          ),
          child: Padding(
            padding: const EdgeInsets.all(LedgerSpace.sm),
            child: Semantics(
              label: widget.label,
              child: prism.TextField(
                decoration: null,
                controller: _controller,
                focusNode: _focus,
                style: LedgerType.body(colors.ink),
                cursorColor: colors.accent,
                keyboardType: widget.keyboard,
                autofocus: widget.autofocus,
                obscureText: obscured,
                enableSuggestions: !obscured && widget.autocorrect,
                autocorrect: !obscured && widget.autocorrect,
                enableIMEPersonalizedLearning:
                    !widget.password &&
                    !widget.sensitiveAmount &&
                    widget.autocorrect,
                textInputAction: widget.multiline
                    ? TextInputAction.newline
                    : TextInputAction.done,
                onChanged: widget.onChanged,
                onSubmitted: widget.onSubmitted,
                maxLines: widget.multiline && !obscured ? 4 : 1,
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
    body: (dialog) {
      final route = ModalRoute.of(dialog)!;
      void submit(String input) {
        if (!route.isActive) return;
        final navigator = Navigator.of(dialog);
        // The selection toolbar is a Prism popup route. A keyboard submit
        // can arrive while it still sits above this dialog.
        navigator.popUntil((candidate) => identical(candidate, route));
        navigator.pop(input);
      }

      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LedgerTextField(
            label: label,
            initial: initial,
            keyboard: keyboard,
            autofocus: true,
            showLabel: false,
            multiline: multiline,
            sensitiveAmount: sensitiveAmount,
            onChanged: (input) => value = input,
            onSubmitted: multiline ? null : submit,
          ),
          const SizedBox(height: LedgerSpace.md),
          LedgerButton(
            label: dialog.strings.apply,
            primary: true,
            onPressed: () => submit(value),
          ),
        ],
      );
    },
  );
}
