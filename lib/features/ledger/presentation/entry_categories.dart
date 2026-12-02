import 'package:accounting/design_system/components.dart';
import 'package:accounting/design_system/motion_section.dart';
import 'package:accounting/design_system/tokens.dart';
import 'package:accounting/features/ledger/data/drift_ledger_repository.dart';
import 'package:accounting/features/ledger/domain/ledger.dart';
import 'package:accounting/features/ledger/presentation/management_components.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/glyph_icon.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

class EntryCategories extends StatefulWidget {
  const EntryCategories({
    super.key,
    required this.catalog,
    required this.options,
    required this.selected,
    required this.onChanged,
  });
  final LedgerCatalog catalog;
  final List<Category> options;
  final String selected;
  final ValueChanged<String>? onChanged;

  @override
  State<EntryCategories> createState() => _EntryCategoriesState();
}

class _EntryCategoriesState extends State<EntryCategories> {
  late String? _expanded =
      widget.catalog.categoryProfiles[widget.selected]?.parentId;

  @override
  void didUpdateWidget(covariant EntryCategories oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.selected != oldWidget.selected) {
      final parent = widget.catalog.categoryProfiles[widget.selected]?.parentId;
      if (_expanded != widget.selected) _expanded = parent;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.options.isEmpty) {
      return Text(
        context.strings.chooseCategory,
        style: LedgerType.label(context.tones.muted),
      );
    }
    final lookup = {for (final item in widget.options) item.id: item};
    final roots = <Category>[];
    final children = <String, List<Category>>{};
    for (final item in widget.options) {
      final parent = widget.catalog.categoryProfiles[item.id]?.parentId;
      if (parent == null || !lookup.containsKey(parent)) {
        roots.add(item);
      } else {
        children.putIfAbsent(parent, () => []).add(item);
      }
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final min = MediaQuery.textScalerOf(context)
            .scale(70)
            .clamp(70.0, 110.0);
        final columns = (constraints.maxWidth / min).floor().clamp(2, 6);
        final size = constraints.maxWidth / columns;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var index = 0; index < roots.length; index += columns) ...[
              Wrap(
                children: [
                  for (final root in roots.skip(index).take(columns))
                    SizedBox(
                      key: ValueKey(root.id),
                      width: size,
                      child: _CategoryTile(
                        catalog: widget.catalog,
                        item: root,
                        active:
                            widget.selected == root.id ||
                            children[root.id]?.any(
                                  (item) => item.id == widget.selected,
                                ) ==
                                true,
                        expanded: children.containsKey(root.id)
                            ? _expanded == root.id
                            : null,
                        onPressed: widget.onChanged == null
                            ? null
                            : () =>
                                  _choose(root, children.containsKey(root.id)),
                      ),
                    ),
                ],
              ),
              _childRow(
                context,
                roots.skip(index).take(columns),
                children,
                size,
              ),
            ],
          ],
        );
      },
    );
  }

  Widget _childRow(
    BuildContext context,
    Iterable<Category> roots,
    Map<String, List<Category>> children,
    double width,
  ) {
    final parent = _expanded;
    final items = roots.any((item) => item.id == parent)
        ? children[parent]
        : null;
    return LedgerSection(
      child: LedgerMotionSwap(
        alignment: Alignment.topCenter,
        child: items == null
            ? const SizedBox.shrink()
            : Padding(
                key: ValueKey(parent),
                padding: const EdgeInsets.fromLTRB(4, 0, 4, 6),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: context.tones.background,
                    borderRadius: LedgerSpace.tile,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(LedgerSpace.xxs),
                    child: Wrap(
                      children: [
                        for (final item in items)
                          SizedBox(
                            key: ValueKey(item.id),
                            width: width - 5,
                            child: _CategoryTile(
                              catalog: widget.catalog,
                              item: item,
                              active: item.id == widget.selected,
                              onPressed: widget.onChanged == null
                                  ? null
                                  : () => widget.onChanged!(item.id),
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

  void _choose(Category item, bool hasChildren) {
    final collapse = _expanded == item.id;
    setState(() => _expanded = hasChildren && !collapse ? item.id : null);
    if (!collapse) widget.onChanged!(item.id);
  }
}

class _CategoryTile extends StatelessWidget {
  const _CategoryTile({
    required this.catalog,
    required this.item,
    required this.active,
    required this.onPressed,
    this.expanded,
  });
  final LedgerCatalog catalog;
  final Category item;
  final bool active;
  final bool? expanded;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = context.tones;
    final duration = LedgerMotion.duration(context, LedgerMotion.quick);
    final style =
        catalog.categoryProfiles[item.id]?.decoration ??
        (item.kind == CategoryKind.expense
            ? expenseDecoration
            : incomeDecoration);
    return Semantics(
      label: item.name,
      selected: active,
      expanded: expanded,
      child: prism.PressSurface(
        fill: const Color(0x00000000),
        shape: RoundedRectangleBorder(borderRadius: LedgerSpace.tile),
        onPressed: onPressed == null
            ? null
            : () {
                LedgerMotion.haptic(context);
                onPressed!();
              },
        child: Padding(
          padding: const EdgeInsets.fromLTRB(3, 4, 3, 6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AnimatedContainer(
                duration: duration,
                curve: LedgerMotion.enter,
                decoration: BoxDecoration(
                  color: active ? colors.highlight : colors.background,
                  borderRadius: LedgerSpace.tile,
                  border: Border.all(
                    color: active ? colors.accent : colors.line,
                  ),
                ),
                child: SizedBox.square(
                  dimension: 40,
                  child: Center(
                    child: GlyphIcon(
                      ledgerSymbol(style.symbol),
                      size: 21,
                      color: active
                          ? colors.accent
                          : ledgerTint(context, style.tint),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: LedgerSpace.xxs),
              AnimatedDefaultTextStyle(
                duration: duration,
                curve: LedgerMotion.enter,
                style: LedgerType.label(active ? colors.accent : colors.ink),
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                child: Text(item.name),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
