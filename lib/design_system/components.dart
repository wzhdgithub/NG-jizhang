import 'dart:math' as math;

import 'package:accounting/app/router/ledger_shared_surface.dart';

import 'package:accounting/design_system/elastic_card.dart';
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
    required this.heading,
    this.collapsible = false,
    this.footer,
    this.bottomSpace = 24,
    this.sharedSurface = false,
    this.resizeForKeyboard = false,
  }) : slivers = null,
       controller = null;

  const LedgerScroll.slivers({
    super.key,
    required this.slivers,
    required this.heading,
    this.controller,
    this.collapsible = false,
    this.bottomSpace = 24,
  }) : children = const [],
       sharedSurface = false,
       resizeForKeyboard = false,
       footer = null;

  final List<Widget> children;
  final List<Widget>? slivers;
  final ScrollController? controller;
  final PageHeading heading;
  final bool collapsible;
  final Widget? footer;
  final double bottomSpace;
  final bool sharedSurface;
  final bool resizeForKeyboard;

  @override
  Widget build(BuildContext context) {
    final colors = context.tones;
    final keyboard = resizeForKeyboard || footer != null
        ? MediaQuery.viewInsetsOf(context).bottom
        : 0.0;
    final layout = Padding(
      padding: EdgeInsets.only(bottom: keyboard),
      child: SafeArea(
        child: LayoutBuilder(
          builder: (context, bounds) {
            final width = bounds.maxWidth;
            final edge = width < 600 ? LedgerSpace.md : LedgerSpace.lg;
            final gutter =
                edge + math.max(0, (width - LedgerSpace.maxWidth) / 2);
            final horizontal = EdgeInsets.symmetric(horizontal: gutter);
            final bodyPadding = horizontal.copyWith(
              top: LedgerSpace.xs,
              bottom: bottomSpace,
            );
            final sections = slivers;
            final scroll = sections == null && !collapsible
                ? ListView(padding: bodyPadding, children: children)
                : CustomScrollView(
                    controller: controller,
                    slivers: [
                      if (collapsible)
                        SliverPersistentHeader(
                          pinned: true,
                          floating: true,
                          delegate: _LedgerTopBar(
                            heading: heading,
                            horizontal: horizontal,
                            scaler: MediaQuery.textScalerOf(context),
                            animate: LedgerMotion.enabled(context),
                          ),
                        ),
                      SliverPadding(
                        padding: bodyPadding,
                        sliver: sections == null
                            ? SliverList.list(children: children)
                            : SliverMainAxisGroup(slivers: sections),
                      ),
                    ],
                  );
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (!collapsible) Padding(padding: horizontal, child: heading),
                Expanded(child: scroll),
                if (footer case final action?)
                  Padding(
                    padding: horizontal.copyWith(
                      top: LedgerSpace.xs,
                      bottom: LedgerSpace.sm,
                    ),
                    child: action,
                  ),
              ],
            );
          },
        ),
      ),
    );
    return sharedSurface
        ? prism.Surface.transparent(
            textStyle: LedgerType.body(colors.ink),
            child: layout,
          )
        : prism.Surface(
            color: colors.background,
            textStyle: LedgerType.body(colors.ink),
            child: layout,
          );
  }
}

class _LedgerTopBar extends SliverPersistentHeaderDelegate {
  const _LedgerTopBar({
    required this.heading,
    required this.horizontal,
    required this.scaler,
    required this.animate,
  });

  final PageHeading heading;
  final EdgeInsets horizontal;
  final TextScaler scaler;
  final bool animate;

  double _extent(double fontSize, double verticalPadding) =>
      math.max(LedgerSpace.controlHeight, scaler.scale(fontSize) * 1.26) +
      2 * verticalPadding;

  @override
  double get minExtent => _extent(LedgerType.navigationSize, LedgerSpace.xxs);

  @override
  double get maxExtent =>
      animate ? _extent(LedgerType.titleSize, LedgerSpace.sm) : minExtent;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    final travel = maxExtent - minExtent;
    final expansion = travel == 0
        ? 0.0
        : 1 - (shrinkOffset / travel).clamp(0.0, 1.0);
    return SizedBox.expand(
      child: ColoredBox(
        color: context.tones.background,
        child: Padding(
          padding: horizontal,
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: heading._row(context, expansion: expansion),
          ),
        ),
      ),
    );
  }

  @override
  bool shouldRebuild(covariant _LedgerTopBar oldDelegate) =>
      heading != oldDelegate.heading ||
      horizontal != oldDelegate.horizontal ||
      scaler != oldDelegate.scaler ||
      animate != oldDelegate.animate;
}

class PageHeading extends StatelessWidget {
  const PageHeading({
    super.key,
    required this.title,
    this.eyebrow,
    this.action,
    this.onBack,
    this.leading,
    this.onTitlePressed,
    this.prominent = false,
  });

  final String title;
  final String? eyebrow;
  final Widget? action;
  final VoidCallback? onBack;
  final Widget? leading;
  final VoidCallback? onTitlePressed;
  final bool prominent;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: LedgerSpace.xxs),
    child: _row(context),
  );

  Widget _row(BuildContext context, {double? expansion}) {
    final colors = context.tones;
    final inline = expansion != null;
    final small = LedgerType.section(colors.ink);
    final large = LedgerType.title(colors.ink);
    final style = inline
        ? TextStyle.lerp(small, large, expansion)!
        : prominent
        ? large
        : small;
    final titleText = Semantics(
      header: true,
      child: Text(
        title,
        style: style,
        maxLines: inline ? 1 : 2,
        overflow: TextOverflow.ellipsis,
      ),
    );
    final description = eyebrow;
    Widget titleContent = description == null
        ? titleText
        : inline
        ? Row(
            textBaseline: TextBaseline.alphabetic,
            crossAxisAlignment: CrossAxisAlignment.baseline,
            children: [
              Flexible(flex: 2, child: titleText),
              const SizedBox(width: LedgerSpace.xs),
              Flexible(child: _contextLabel(context, description)),
            ],
          )
        : Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [titleText, _contextLabel(context, description)],
          );
    if (onTitlePressed case final open?) {
      titleContent = prism.PressSurface(
        fill: const Color(0x00000000),
        shape: RoundedRectangleBorder(borderRadius: LedgerSpace.tile),
        minimum: const BoxConstraints(minHeight: LedgerSpace.controlHeight),
        onPressed: open,
        child: Row(
          children: [
            if (leading case final icon?) ...[
              icon,
              const SizedBox(width: LedgerSpace.xs),
            ],
            Flexible(child: titleContent),
            const SizedBox(width: LedgerSpace.xxs),
            GlyphIcon(Glyphs.chevronDown, color: colors.muted, size: 16),
          ],
        ),
      );
    }
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: LedgerSpace.controlHeight),
      child: Row(
        children: [
          if (onBack case final back?) ...[
            LedgerIconButton(
              glyph: Glyphs.arrowBack,
              label: context.strings.back,
              onPressed: back,
            ),
            const SizedBox(width: LedgerSpace.xs),
          ],
          Expanded(child: titleContent),
          if (action case final actions?) ...[
            const SizedBox(width: LedgerSpace.xs),
            actions,
          ],
        ],
      ),
    );
  }

  Widget _contextLabel(BuildContext context, String text) => Text(
    text,
    style: LedgerType.label(context.tones.muted),
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
  );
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
    this.quiet = false,
  });
  final Glyph glyph;
  final String label;
  final VoidCallback? onPressed;
  final bool quiet;

  @override
  Widget build(BuildContext context) {
    final colors = context.tones;
    return Semantics(
      label: label,
      button: true,
      enabled: onPressed != null,
      excludeSemantics: true,
      onTap: onPressed,
      child: LedgerPressFeedback(
        enabled: onPressed != null,
        child: prism.PressSurface(
          fill: quiet ? const Color(0x00000000) : colors.surface,
          shape: prism.AppShape.full,
          side: quiet ? BorderSide.none : BorderSide(color: colors.line),
          onPressed: onPressed,
          child: SizedBox.square(
            dimension: LedgerSpace.controlHeight,
            child: Center(
              child: GlyphIcon(
                glyph,
                size: 20,
                color: onPressed == null ? colors.muted : colors.ink,
              ),
            ),
          ),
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
    this.danger = false,
    this.glyph,
    this.animateLabel = false,
    this.padding = const EdgeInsets.symmetric(
      horizontal: LedgerSpace.md,
      vertical: LedgerSpace.sm,
    ),
  });
  final String label;
  final VoidCallback? onPressed;
  final bool primary;
  final bool danger;
  final Glyph? glyph;
  final bool animateLabel;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final colors = context.tones;
    final enabled = onPressed != null;
    final ink = enabled && danger
        ? colors.warm
        : enabled && primary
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
    return LedgerPressFeedback(
      enabled: enabled,
      child: prism.PressSurface(
        fill: enabled && danger
            ? colors.warm.withValues(alpha: .08)
            : enabled && primary
            ? colors.accent
            : colors.surface,
        shape: RoundedRectangleBorder(borderRadius: LedgerSpace.control),
        side: danger && enabled
            ? BorderSide(color: colors.warm.withValues(alpha: .45))
            : primary && enabled
            ? BorderSide.none
            : BorderSide(color: colors.line),
        padding: padding,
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
  final ValueChanged<T>? onChanged;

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
                        onPressed: onChanged == null
                            ? null
                            : () {
                                if (option != value) {
                                  LedgerMotion.haptic(context);
                                }
                                onChanged!(option);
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
    this.subtitleSuffix,
    required this.glyph,
    this.iconColor,
    this.onOpen,
    this.onContextMenu,
    this.coveredBottom = 0,
    this.sharedBackground,
    this.trailing,
    this.onPressed,
    this.compact = false,
    this.expanded,
    this.chevronWithTrailing = false,
    this.titleFlex = 1,
    this.fitTitle = false,
    this.dense = false,
    this.showPressEffect = true,
    this.disabled = false,
    this.adaptiveTrailing,
  });

  final String title;
  final String? subtitle;
  final String? subtitleSuffix;
  final Glyph glyph;
  final Color? iconColor;
  final ValueChanged<LedgerTransitionOrigin?>? onOpen;
  final void Function(BuildContext, Offset?)? onContextMenu;
  final double coveredBottom;
  final Color? sharedBackground;
  final Widget? trailing;
  final VoidCallback? onPressed;
  final bool compact;
  final bool? expanded;
  final bool chevronWithTrailing;
  final int titleFlex;
  final bool fitTitle;
  final bool dense;
  final bool showPressEffect;
  final bool disabled;
  final Widget? adaptiveTrailing;

  @override
  Widget build(BuildContext context) {
    final colors = context.tones;
    final badgeStyle = LedgerBadgeStyle(
      glyph,
      iconColor ?? colors.highlightInk,
      compact
          ? const Color(0x00000000)
          : iconColor?.withValues(alpha: .12) ?? colors.highlight,
      20,
    );
    final badge = SizedBox.square(
      dimension: compact || dense ? 32 : 36,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: badgeStyle.fill,
          borderRadius: LedgerSpace.tile,
        ),
        child: Center(
          child: GlyphIcon(glyph, size: badgeStyle.size, color: badgeStyle.ink),
        ),
      ),
    );
    assert(onOpen == null || onPressed == null);
    final open = onOpen;
    final pressed = open == null
        ? onPressed
        : () => open(
            LedgerTransitionOrigin.capture(
              context,
              color: sharedBackground ?? colors.background,
              radius: LedgerSpace.control.topLeft.x,
              bottomInset: coveredBottom,
            ),
          );
    final titleText = Text(
      title,
      style: LedgerType.item(disabled ? colors.muted : colors.ink),
    );
    assert(trailing == null || adaptiveTrailing == null);
    final trailingContent = adaptiveTrailing;
    Widget columns({required bool stackTrailing}) => Row(
      children: [
        if (open == null)
          badge
        else
          LedgerSharedElement(
            LedgerSharedSlot.badge,
            badge: badgeStyle,
            radius: LedgerSpace.tile.topLeft.x,
            child: badge,
          ),
        const SizedBox(width: LedgerSpace.sm),
        Expanded(
          flex: titleFlex,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (fitTitle)
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(
                    title,
                    style: LedgerType.item(colors.ink),
                    maxLines: 1,
                  ),
                )
              else if (open != null)
                LedgerSharedElement(LedgerSharedSlot.category, child: titleText)
              else
                titleText,
              if (subtitle != null)
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: LedgerSpace.xxs,
                  children: [
                    Text(subtitle!, style: LedgerType.label(colors.muted)),
                    if (subtitleSuffix != null)
                      Text(
                        onContextMenu != null || adaptiveTrailing != null
                            ? subtitleSuffix!
                            : '· $subtitleSuffix',
                        style: LedgerType.label(colors.muted),
                      ),
                  ],
                ),
            ],
          ),
        ),
        if (trailingContent != null && !stackTrailing) ...[
          const SizedBox(width: LedgerSpace.xs),
          Flexible(flex: 2, child: trailingContent),
        ],
        if (trailing != null) ...[
          const SizedBox(width: LedgerSpace.xs),
          trailing!,
        ],
        if (pressed != null &&
            (trailing == null && trailingContent == null ||
                chevronWithTrailing))
          TweenAnimationBuilder<double>(
            tween: Tween(end: expanded == true ? math.pi : 0),
            duration: LedgerMotion.duration(
              context,
              expanded == null ? Duration.zero : LedgerMotion.standard,
            ),
            curve: LedgerMotion.enter,
            builder: (context, angle, child) =>
                Transform.rotate(angle: angle, child: child),
            child: GlyphIcon(
              expanded == null ? Glyphs.chevronForward : Glyphs.chevronDown,
              size: 17,
              color: colors.muted,
            ),
          ),
      ],
    );
    final row = Padding(
      padding: EdgeInsets.symmetric(
        vertical: dense ? 6 : LedgerSpace.xs,
        horizontal: LedgerSpace.xxs,
      ),
      child: trailingContent == null
          ? columns(stackTrailing: false)
          : LayoutBuilder(
              builder: (context, bounds) {
                final inlineWidth =
                    240 * MediaQuery.textScalerOf(context).scale(14) / 14;
                if (bounds.maxWidth >= inlineWidth) {
                  return columns(stackTrailing: false);
                }
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    columns(stackTrailing: true),
                    const SizedBox(height: LedgerSpace.xxs),
                    trailingContent,
                  ],
                );
              },
            ),
    );
    if (disabled) {
      return Semantics(button: true, enabled: false, child: row);
    }
    if (pressed == null) return row;
    final menu = onContextMenu;
    final surface = Semantics(
      expanded: expanded,
      onLongPress: menu == null ? null : () => menu(context, null),
      child: prism.PressSurface(
        fill: const Color(0x00000000),
        shape: RoundedRectangleBorder(borderRadius: LedgerSpace.control),
        look: showPressEffect ? prism.PressLook.ink : prism.PressLook.none,
        onPressed: pressed,
        minimum: const BoxConstraints(minHeight: LedgerSpace.controlHeight),
        child: row,
      ),
    );
    if (menu == null) return surface;
    return GestureDetector(
      excludeFromSemantics: true,
      behavior: HitTestBehavior.translucent,
      onLongPressStart: (details) => menu(context, details.globalPosition),
      onSecondaryTapUp: (details) => menu(context, details.globalPosition),
      child: LedgerPressFeedback(enabled: true, child: surface),
    );
  }
}

class DetailValue extends StatelessWidget {
  const DetailValue(
    this.label,
    this.value, {
    super.key,
    this.animateValue = false,
    this.monetary = false,
  });

  final String label;
  final String value;
  final bool animateValue;
  final bool monetary;

  @override
  Widget build(BuildContext context) {
    final colors = context.tones;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: LedgerSpace.sm),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: Text(label, style: LedgerType.body(colors.muted)),
              ),
              const SizedBox(width: LedgerSpace.md),
              Flexible(
                child: monetary
                    ? LedgerMotionAmount(
                        value,
                        animate: animateValue && !AmountPrivacy.hides(context),
                        textAlign: TextAlign.end,
                        style: LedgerType.amount(colors.ink),
                      )
                    : LedgerMotionSwap(
                        duration: animateValue && !AmountPrivacy.hides(context)
                            ? LedgerMotion.quick
                            : Duration.zero,
                        alignment: AlignmentDirectional.centerEnd,
                        child: Text(
                          value,
                          key: ValueKey(value),
                          textAlign: TextAlign.end,
                          style: LedgerType.body(colors.ink),
                        ),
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

class LedgerMetric extends StatelessWidget {
  const LedgerMetric(
    this.label,
    this.value, {
    super.key,
    this.tone,
    this.labelTone,
  });
  final String label;
  final String value;
  final Color? tone;
  final Color? labelTone;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label, style: LedgerType.label(labelTone ?? context.tones.muted)),
      const SizedBox(height: LedgerSpace.xxs),
      LedgerMotionAmount(
        value,
        style: LedgerType.amount(tone ?? context.tones.ink),
        animate: !AmountPrivacy.hides(context),
      ),
    ],
  );
}

class LedgerMetrics extends StatelessWidget {
  const LedgerMetrics({super.key, required this.metrics});
  final List<LedgerMetric> metrics;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
      final gap = LedgerSpace.sm;
      final columns =
          ((box.maxWidth + gap) /
                  ((metrics.length == 3 ? 68 : 82) * scale + gap))
              .floor()
              .clamp(1, metrics.length);
      final width = (box.maxWidth - gap * (columns - 1)) / columns;
      return Wrap(
        spacing: gap,
        runSpacing: LedgerSpace.sm,
        children: [
          for (final metric in metrics) SizedBox(width: width, child: metric),
        ],
      );
    },
  );
}

class LedgerPanel extends StatelessWidget {
  const LedgerPanel({
    super.key,
    required this.child,
    this.inset = const EdgeInsets.all(LedgerSpace.md),
    this.elasticStrength = 0,
    this.elasticDrag = true,
  });
  final Widget child;
  final EdgeInsetsGeometry inset;
  final double elasticStrength;
  final bool elasticDrag;

  @override
  Widget build(BuildContext context) {
    final colors = context.tones;
    final border = Border.all(color: colors.line.withValues(alpha: .62));
    final content = Padding(padding: inset, child: child);
    if (elasticStrength > 0) {
      return ElasticCard(
        color: colors.surface,
        radius: LedgerSpace.panel,
        border: border,
        strength: elasticStrength,
        draggable: elasticDrag,
        child: content,
      );
    }
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: LedgerSpace.panel,
        border: border,
      ),
      child: content,
    );
  }
}

class LedgerActionGroup extends StatelessWidget {
  const LedgerActionGroup({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => LedgerPanel(
    inset: const EdgeInsets.symmetric(horizontal: LedgerSpace.xs),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (index, child) in children.indexed) ...[
          if (index != 0) const LedgerRule(),
          child,
        ],
      ],
    ),
  );
}

class LedgerBalancePanel extends StatelessWidget {
  const LedgerBalancePanel({
    super.key,
    required this.label,
    required this.value,
    required this.breakdown,
    this.caption,
    this.dense = false,
    this.elastic = true,
  });
  final String label;
  final String value;
  final String? caption;
  final bool dense;
  final bool elastic;
  final List<(String, String)> breakdown;

  @override
  Widget build(BuildContext context) {
    final colors = context.tones;
    final content = CustomPaint(
      painter: _BalanceAccent(colors.balanceInk),
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: LedgerSpace.md,
          vertical: dense ? LedgerSpace.sm : LedgerSpace.md,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: LedgerSpace.xs,
              runSpacing: LedgerSpace.xxs,
              children: [
                Text(label, style: LedgerType.body(colors.balanceMuted)),
                if (caption != null)
                  Text(caption!, style: LedgerType.label(colors.balanceMuted)),
              ],
            ),
            const SizedBox(height: LedgerSpace.xxs),
            LedgerMotionAmount(
              value,
              style: LedgerType.amount(
                colors.balanceInk,
                size: dense ? 34 : 36,
                emphasized: true,
              ),
              animate: !AmountPrivacy.hides(context),
            ),
            const SizedBox(height: LedgerSpace.xs),
            SizedBox(
              height: 1,
              child: ColoredBox(
                color: colors.balanceInk.withValues(alpha: .30),
              ),
            ),
            const SizedBox(height: LedgerSpace.xs),
            LedgerMetrics(
              metrics: [
                for (final (label, value) in breakdown)
                  LedgerMetric(
                    label,
                    value,
                    tone: colors.balanceInk,
                    labelTone: colors.balanceMuted,
                  ),
              ],
            ),
          ],
        ),
      ),
    );
    if (elastic) {
      return ElasticCard(
        color: colors.balance,
        radius: LedgerSpace.panel,
        clipContent: true,
        holdToDrag: LedgerMotion.cardHold,
        child: content,
      );
    }
    return ClipRRect(
      borderRadius: LedgerSpace.panel,
      child: ColoredBox(color: colors.balance, child: content),
    );
  }
}

class _BalanceAccent extends CustomPainter {
  const _BalanceAccent(this.ink);
  final Color ink;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final path = Path()
      ..moveTo(w, 0)
      ..lineTo(w, h * .26)
      ..cubicTo(w * .76, h * .23, w * .76, h * .58, w * .52, h * .62)
      ..cubicTo(w * .68, h * .40, w * .68, h * .12, w, 0)
      ..close();
    canvas.drawPath(path, Paint()..color = ink.withValues(alpha: .08));
  }

  @override
  bool shouldRepaint(_BalanceAccent oldDelegate) => ink != oldDelegate.ink;
}
