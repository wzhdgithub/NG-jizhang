import 'package:accounting/design_system/tokens.dart';
import 'package:accounting/features/security/presentation/privacy_scope.dart';
import 'package:accounting/l10n/generated/app_localizations.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/glyph.dart';
import 'package:prism_ui/icons/glyph_icon.dart';
import 'package:prism_ui/icons/glyphs.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

extension LedgerContext on BuildContext {
  AppLocalizations get strings => AppLocalizations.of(this)!;
  LedgerColors get tones => LedgerColors.of(this);
}

class LedgerScroll extends StatelessWidget {
  const LedgerScroll({
    super.key,
    required this.children,
    this.heading,
    this.bottomSpace = 24,
  }) : slivers = null,
       controller = null;

  const LedgerScroll.slivers({
    super.key,
    required this.slivers,
    this.controller,
    this.bottomSpace = 24,
  }) : children = const [],
       heading = null;

  final List<Widget> children;
  final List<Widget>? slivers;
  final ScrollController? controller;
  final Widget? heading;
  final double bottomSpace;

  @override
  Widget build(BuildContext context) {
    final colors = context.tones;
    return prism.Surface(
      color: colors.background,
      textStyle: LedgerType.body(colors.ink),
      child: LayoutBuilder(
        builder: (context, bounds) {
          final edge = bounds.maxWidth < 350 ? LedgerSpace.md : LedgerSpace.lg;
          final margin = ((bounds.maxWidth - LedgerSpace.maxWidth) / 2).clamp(
            0.0,
            double.infinity,
          );
          final safeArea = MediaQuery.paddingOf(context);
          final insets = EdgeInsets.fromLTRB(
            edge + margin + safeArea.left,
            heading == null ? safeArea.top + LedgerSpace.md : 0,
            edge + margin + safeArea.right,
            bottomSpace,
          );
          final sections = slivers;
          final scroll = Padding(
            padding: EdgeInsets.only(bottom: safeArea.bottom),
            child: sections == null
                ? ListView(padding: insets, children: children)
                : CustomScrollView(
                    controller: controller,
                    slivers: [
                      SliverPadding(
                        padding: insets,
                        sliver: SliverMainAxisGroup(slivers: sections),
                      ),
                    ],
                  ),
          );
          final pageHeading = heading;
          if (pageHeading == null) return scroll;
          return Column(
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(
                  insets.left,
                  safeArea.top + LedgerSpace.md,
                  insets.right,
                  0,
                ),
                child: pageHeading,
              ),
              Expanded(child: scroll),
            ],
          );
        },
      ),
    );
  }
}

class PageHeading extends StatelessWidget {
  const PageHeading({
    super.key,
    required this.title,
    this.eyebrow,
    this.action,
    this.onBack,
    this.compact = false,
  });

  final String title;
  final String? eyebrow;
  final Widget? action;
  final VoidCallback? onBack;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final colors = context.tones;
    return Padding(
      padding: EdgeInsets.only(
        bottom: compact ? LedgerSpace.sm : LedgerSpace.lg,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          if (onBack != null) ...[
            LedgerIconButton(
              glyph: Glyphs.arrowBack,
              label: context.strings.back,
              onPressed: onBack!,
            ),
            const SizedBox(width: LedgerSpace.xs),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (eyebrow != null) ...[
                  Text(eyebrow!, style: LedgerType.label(colors.muted)),
                  const SizedBox(height: LedgerSpace.xxs),
                ],
                Semantics(
                  header: true,
                  child: Text(
                    title,
                    style: compact
                        ? LedgerType.section(colors.ink)
                        : LedgerType.title(colors.ink),
                  ),
                ),
              ],
            ),
          ),
          if (action != null) ...[
            const SizedBox(width: LedgerSpace.xs),
            action!,
          ],
        ],
      ),
    );
  }
}

class SectionHeading extends StatelessWidget {
  const SectionHeading(this.text, {super.key, this.trailing});

  final String text;
  final String? trailing;

  @override
  Widget build(BuildContext context) {
    final colors = context.tones;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: LedgerSpace.sm),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Text(text, style: LedgerType.section(colors.ink)),
            ),
          ),
          if (trailing != null)
            Text(trailing!, style: LedgerType.label(colors.muted)),
        ],
      ),
    );
  }
}

class LedgerIconButton extends StatelessWidget {
  const LedgerIconButton({
    super.key,
    required this.glyph,
    required this.label,
    required this.onPressed,
  });
  final Glyph glyph;
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = context.tones;
    return Semantics(
      label: label,
      button: true,
      excludeSemantics: true,
      onTap: onPressed,
      child: prism.PressSurface(
        fill: colors.surface,
        shape: prism.AppShape.full,
        side: BorderSide(color: colors.line),
        onPressed: onPressed,
        child: SizedBox.square(
          dimension: LedgerSpace.controlHeight,
          child: Center(child: GlyphIcon(glyph, size: 22, color: colors.ink)),
        ),
      ),
    );
  }
}

class LedgerButton extends StatelessWidget {
  const LedgerButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.primary = false,
    this.glyph,
    this.animateLabel = false,
  });
  final String label;
  final VoidCallback? onPressed;
  final bool primary;
  final Glyph? glyph;
  final bool animateLabel;

  @override
  Widget build(BuildContext context) {
    final colors = context.tones;
    final enabled = onPressed != null;
    final ink = enabled && primary
        ? colors.accentInk
        : enabled
        ? colors.ink
        : colors.muted;
    final text = Text(
      label,
      key: animateLabel ? ValueKey(label) : null,
      textAlign: TextAlign.center,
      style: LedgerType.body(ink),
    );
    return prism.PressSurface(
      fill: enabled && primary ? colors.accent : colors.surface,
      shape: prism.AppShape.full,
      side: primary && enabled
          ? BorderSide.none
          : BorderSide(color: colors.line),
      padding: const EdgeInsets.symmetric(
        horizontal: LedgerSpace.md,
        vertical: LedgerSpace.sm,
      ),
      minimum: const BoxConstraints(minHeight: LedgerSpace.controlHeight),
      onPressed: onPressed,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (glyph != null) ...[
            GlyphIcon(glyph!, color: ink, size: 19),
            const SizedBox(width: LedgerSpace.xs),
          ],
          Flexible(
            child: animateLabel && !AmountPrivacy.hides(context)
                ? LedgerMotionSwap(child: text)
                : text,
          ),
        ],
      ),
    );
  }
}

class LedgerSegments<T> extends StatelessWidget {
  const LedgerSegments({
    super.key,
    required this.values,
    required this.value,
    required this.onChanged,
  });
  final List<(T, String)> values;
  final T value;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = context.tones;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: LedgerSpace.tile,
        border: Border.all(color: colors.line),
      ),
      child: Padding(
        padding: const EdgeInsets.all(LedgerSpace.xxs),
        child: LayoutBuilder(
          builder: (context, bounds) => Stack(
            children: [
              if (values.indexWhere((item) => item.$1 == value) case final index
                  when index >= 0)
                AnimatedPositionedDirectional(
                  start: bounds.maxWidth / values.length * index,
                  width: bounds.maxWidth / values.length,
                  top: 0,
                  bottom: 0,
                  duration: LedgerMotion.duration(
                    context,
                    LedgerMotion.standard,
                  ),
                  curve: LedgerMotion.enter,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: colors.highlight,
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
              Row(
                children: [
                  for (final (option, label) in values)
                    Expanded(
                      child: prism.PressSurface(
                        fill: const Color(0x00000000),
                        foreground: value == option
                            ? colors.highlightInk
                            : colors.muted,
                        selected: value == option,
                        shape: const RoundedRectangleBorder(
                          borderRadius: BorderRadius.all(Radius.circular(10)),
                        ),
                        minimum: const BoxConstraints(
                          minHeight: LedgerSpace.controlHeight,
                        ),
                        padding: const EdgeInsets.all(LedgerSpace.xxs),
                        onPressed: () {
                          if (option != value) LedgerMotion.haptic(context);
                          onChanged(option);
                        },
                        child: Text(
                          label,
                          textAlign: TextAlign.center,
                          style: LedgerType.label(
                            value == option
                                ? colors.highlightInk
                                : colors.muted,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class LedgerRule extends StatelessWidget {
  const LedgerRule({super.key});

  @override
  Widget build(BuildContext context) =>
      SizedBox(height: 1, child: ColoredBox(color: context.tones.line));
}

class LedgerOption extends StatelessWidget {
  const LedgerOption({
    super.key,
    required this.title,
    this.subtitle,
    required this.glyph,
    this.iconColor,
    this.iconHeroTag,
    this.trailing,
    this.onPressed,
    this.compact = false,
  });

  final String title;
  final String? subtitle;
  final Glyph glyph;
  final Color? iconColor;
  final Object? iconHeroTag;
  final Widget? trailing;
  final VoidCallback? onPressed;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final colors = context.tones;
    final badge = SizedBox.square(
      dimension: compact ? 32 : 40,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: colors.highlight,
          borderRadius: LedgerSpace.tile,
        ),
        child: Center(
          child: GlyphIcon(
            glyph,
            size: 20,
            color: iconColor ?? colors.highlightInk,
          ),
        ),
      ),
    );
    final heroTag = iconHeroTag;
    final row = Padding(
      padding: EdgeInsets.symmetric(
        vertical: compact ? LedgerSpace.xs : LedgerSpace.sm,
        horizontal: LedgerSpace.xxs,
      ),
      child: Row(
        children: [
          if (heroTag != null && LedgerMotion.enabled(context))
            Hero(tag: heroTag, transitionOnUserGestures: true, child: badge)
          else
            badge,
          const SizedBox(width: LedgerSpace.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: LedgerType.body(colors.ink)),
                if (subtitle != null)
                  Text(subtitle!, style: LedgerType.label(colors.muted)),
              ],
            ),
          ),
          if (trailing != null) ...[
            const SizedBox(width: LedgerSpace.xs),
            trailing!,
          ],
          if (trailing == null && onPressed != null)
            GlyphIcon(Glyphs.chevronForward, size: 17, color: colors.muted),
        ],
      ),
    );
    if (onPressed == null) return row;
    return prism.PressSurface(
      fill: const Color(0x00000000),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(12)),
      ),
      onPressed: onPressed,
      child: row,
    );
  }
}

class DetailValue extends StatelessWidget {
  const DetailValue(
    this.label,
    this.value, {
    super.key,
    this.animateValue = false,
  });

  final String label;
  final String value;
  final bool animateValue;

  @override
  Widget build(BuildContext context) {
    final colors = context.tones;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: LedgerSpace.md),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: Text(label, style: LedgerType.body(colors.muted)),
              ),
              const SizedBox(width: LedgerSpace.md),
              Flexible(
                child: LedgerMotionAmount(
                  value,
                  animate: animateValue && !AmountPrivacy.hides(context),
                  textAlign: TextAlign.end,
                  style: LedgerType.amount(colors.ink),
                ),
              ),
            ],
          ),
        ),
        const LedgerRule(),
      ],
    );
  }
}
