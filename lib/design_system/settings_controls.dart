import 'package:accounting/design_system/components.dart';
import 'package:accounting/design_system/tokens.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

class LedgerSwitch extends StatelessWidget {
  const LedgerSwitch(
    this.title, {
    super.key,
    required this.value,
    required this.onChanged,
    this.subtitle,
  });

  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    void change(bool next) {
      LedgerMotion.haptic(context);
      onChanged?.call(next);
    }

    return _SettingChoice(
      title: title,
      subtitle: subtitle,
      enabled: onChanged != null,
      onTap: onChanged == null ? null : () => change(!value),
      control: prism.Switch(
        value: value,
        onChanged: onChanged == null ? null : change,
      ),
    );
  }
}

class LedgerCheckbox extends StatelessWidget {
  const LedgerCheckbox(
    this.title, {
    super.key,
    required this.value,
    required this.onChanged,
  });

  final String title;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    void change(bool? next) {
      LedgerMotion.haptic(context);
      onChanged?.call(next == true);
    }

    return _SettingChoice(
      title: title,
      enabled: onChanged != null,
      onTap: onChanged == null ? null : () => change(!value),
      control: prism.Checkbox(
        value: value,
        onChanged: onChanged == null ? null : change,
      ),
    );
  }
}

class _SettingChoice extends StatelessWidget {
  const _SettingChoice({
    required this.title,
    required this.enabled,
    required this.onTap,
    required this.control,
    this.subtitle,
  });

  final String title;
  final bool enabled;
  final VoidCallback? onTap;
  final Widget control;
  final String? subtitle;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Semantics(
      onTap: onTap,
      child: Row(
        children: [
          Expanded(
            child: GestureDetector(
              excludeFromSemantics: true,
              behavior: HitTestBehavior.opaque,
              onTap: onTap,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: LedgerSpace.xs),
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: LedgerType.item(
                            enabled ? context.tones.ink : context.tones.muted,
                          ),
                        ),
                        if (subtitle != null)
                          Text(
                            subtitle!,
                            style: LedgerType.label(context.tones.muted),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: LedgerSpace.xs),
          control,
        ],
      ),
    ),
  );
}

class LedgerSettingsGroup extends StatelessWidget {
  const LedgerSettingsGroup(this.title, this.rows, {super.key});

  final String title;
  final List<Widget> rows;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: LedgerSpace.sm),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeading(title),
        LedgerPanel(
          inset: const EdgeInsets.symmetric(horizontal: LedgerSpace.sm),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (index, row) in rows.indexed) ...[
                if (index != 0) const LedgerRule(),
                row,
              ],
            ],
          ),
        ),
      ],
    ),
  );
}
