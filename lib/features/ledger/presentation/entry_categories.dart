import 'dart:math' as math;

import 'package:accounting/design_system/components.dart';
import 'package:accounting/design_system/motion_section.dart';
import 'package:accounting/design_system/tokens.dart';
import 'package:accounting/features/ledger/data/drift_ledger_repository.dart';
import 'package:accounting/features/ledger/domain/ledger.dart';
import 'package:accounting/features/ledger/presentation/management_components.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/glyph_icon.dart';
import 'package:prism_ui/icons/glyphs.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

class EntryCategories extends StatefulWidget {
  const EntryCategories({
    super.key,
    required this.catalog,
    required this.options,
    required this.selected,
    required this.onChanged,
    required this.tools,
    this.leading,
  });

  final LedgerCatalog catalog;
  final List<Category> options;
  final String selected;
  final ValueChanged<String>? onChanged;
  final Widget tools;
  final Widget? leading;

  @override
  State<EntryCategories> createState() => _EntryCategoriesState();
}

class _EntryCategoriesState extends State<EntryCategories> {
  final _children = <String, List<Category>>{};
  final _parents = <String, String>{};
  final _roots = <Category>[];
  ScrollController? _gridScroll;
  String? _branch;
  String? _picked;

  @override
  void initState() {
    super.initState();
    _index();
    _branch = _parents[widget.selected];
  }

  @override
  void didUpdateWidget(covariant EntryCategories oldWidget) {
    super.didUpdateWidget(oldWidget);
    final changed =
        oldWidget.catalog != widget.catalog ||
        !listEquals(oldWidget.options, widget.options);
    if (changed) _index();
    if (changed ||
        (widget.selected != oldWidget.selected && widget.selected != _picked)) {
      _branch = _parents[widget.selected];
    }
    _picked = null;
  }

  @override
  void dispose() {
    _gridScroll?.dispose();
    super.dispose();
  }

  void _index() {
    _children.clear();
    _parents.clear();
    _roots.clear();
    final ids = widget.options.map((item) => item.id).toSet();
    for (final item in widget.options) {
      final parent = widget.catalog.categoryProfiles[item.id]?.parentId;
      if (parent == null || parent == item.id || !ids.contains(parent)) {
        _roots.add(item);
      } else {
        _parents[item.id] = parent;
        _children.putIfAbsent(parent, () => []).add(item);
      }
    }
  }

  Set<String> _path(String id) {
    final path = <String>{};
    for (String? item = id; item != null && path.add(item);) {
      item = _parents[item];
    }
    return path;
  }

  void _choose(Category item) {
    if (_branch != null &&
        _path(_branch!).contains(item.id) &&
        _path(widget.selected).contains(item.id)) {
      setState(() => _branch = null);
      return;
    }
    setState(() {
      _branch = _children.containsKey(item.id) ? item.id : _parents[item.id];
      _picked = widget.selected == item.id ? null : item.id;
    });
    if (widget.selected != item.id) widget.onChanged!(item.id);
  }

  @override
  Widget build(BuildContext context) {
    final path = _path(widget.selected);
    final branch = _branch;
    final branchPath = branch == null ? const <String>{} : _path(branch);
    final items = _children[branch];
    final scaler = MediaQuery.textScalerOf(context);
    final labelLine = (scaler.scale(12) * 1.35).ceilToDouble();
    final tileHeight = 40 + 2 * labelLine;
    final normalChildHeight = math.max(
      LedgerSpace.controlHeight,
      2 * labelLine + 8,
    );
    return LayoutBuilder(
      builder: (context, bounds) {
        final columns = (bounds.maxWidth / scaler.scale(72).clamp(72, 110))
            .floor()
            .clamp(1, 6);
        final compactHeight = math.max(
          LedgerSpace.controlHeight,
          24 + labelLine,
        );
        final denseGrid =
            bounds.maxHeight < tileHeight + normalChildHeight + LedgerSpace.xxs;
        final childHeight = denseGrid
            ? math.max(44.0, labelLine + 8)
            : normalChildHeight;
        final pinChildren =
            bounds.maxHeight >= compactHeight + childHeight + LedgerSpace.xxs;
        final rowHeight = denseGrid ? compactHeight : tileHeight;
        final scroll = _gridScroll ??= ScrollController(
          initialScrollOffset:
              (math.max(
                    0,
                    _roots.indexWhere((item) => path.contains(item.id)),
                  ) ~/
                  columns) *
              (rowHeight + LedgerSpace.xxs),
        );
        final strip = items == null
            ? null
            : _childStrip(
                context,
                branch!,
                items,
                path,
                childHeight,
                dense: denseGrid,
              );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: CustomScrollView(
                key: const PageStorageKey('entry-category-grid'),
                controller: scroll,
                primary: false,
                slivers: [
                  if (widget.leading case final leading?)
                    SliverToBoxAdapter(child: leading),
                  if (_roots.isEmpty)
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          vertical: LedgerSpace.sm,
                        ),
                        child: Text(
                          context.strings.chooseCategory,
                          style: LedgerType.label(context.tones.muted),
                        ),
                      ),
                    ),
                  SliverGrid.builder(
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: columns,
                      mainAxisExtent: rowHeight,
                      mainAxisSpacing: LedgerSpace.xxs,
                      crossAxisSpacing: LedgerSpace.xxs,
                    ),
                    itemCount: _roots.length,
                    itemBuilder: (context, index) {
                      final item = _roots[index];
                      return _tile(
                        context,
                        item,
                        active: path.contains(item.id),
                        dense: denseGrid,
                        expanded: _children.containsKey(item.id)
                            ? branchPath.contains(item.id)
                            : null,
                      );
                    },
                  ),
                  if (!pinChildren && strip != null)
                    SliverToBoxAdapter(child: strip),
                  SliverToBoxAdapter(child: widget.tools),
                ],
              ),
            ),
            if (pinChildren)
              LedgerSection(duration: LedgerMotion.quick, child: strip),
          ],
        );
      },
    );
  }

  Widget _childStrip(
    BuildContext context,
    String branch,
    List<Category> items,
    Set<String> path,
    double height, {
    required bool dense,
  }) {
    final parent = _parents[branch];
    return Padding(
      padding: const EdgeInsets.only(top: LedgerSpace.xxs),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: context.tones.background,
          borderRadius: LedgerSpace.tile,
        ),
        child: SizedBox(
          height: height,
          child: LedgerReveal(
            key: PageStorageKey('entry-children-$branch'),
            child: Row(
              children: [
                if (parent != null)
                  LedgerIconButton(
                    glyph: Glyphs.arrowBack,
                    label: context.strings.back,
                    quiet: true,
                    onPressed: () => setState(() => _branch = parent),
                  ),
                Expanded(
                  child: _EntryChildList(
                    key: ValueKey(branch),
                    extent: MediaQuery.textScalerOf(context)
                        .scale(94)
                        .clamp(94, 152),
                    count: items.length,
                    selectedIndex: items.indexWhere(
                      (item) => path.contains(item.id),
                    ),
                    builder: (context, index) {
                      final item = items[index];
                      return _tile(
                        context,
                        item,
                        active: path.contains(item.id),
                        expanded: _children.containsKey(item.id) ? false : null,
                        compact: true,
                        dense: dense,
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _tile(
    BuildContext context,
    Category item, {
    required bool active,
    bool? expanded,
    bool compact = false,
    bool dense = false,
  }) {
    final colors = context.tones;
    final style =
        widget.catalog.categoryProfiles[item.id]?.decoration ??
        (item.kind == CategoryKind.expense
            ? expenseDecoration
            : incomeDecoration);
    final icon = GlyphIcon(
      ledgerSymbol(style.symbol),
      size: compact || dense ? 16 : 24,
      color: ledgerTint(context, style.tint),
    );
    final name = Text(
      item.name,
      maxLines: dense ? 1 : 2,
      overflow: TextOverflow.ellipsis,
      textAlign: compact ? TextAlign.start : TextAlign.center,
      style: LedgerType.label(active ? colors.highlightInk : colors.ink),
    );
    return Semantics(
      key: ValueKey(item.id),
      expanded: expanded,
      child: prism.PressSurface(
        fill: active
            ? colors.highlight
            : compact
            ? const Color(0x00000000)
            : colors.background,
        side: active ? BorderSide(color: colors.accent) : BorderSide.none,
        selected: active,
        look: prism.PressLook.tint,
        shape: RoundedRectangleBorder(borderRadius: LedgerSpace.tile),
        onPressed: widget.onChanged == null
            ? null
            : () {
                LedgerMotion.haptic(context);
                _choose(item);
              },
        padding: const EdgeInsets.all(LedgerSpace.xxs),
        child: compact
            ? Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  icon,
                  const SizedBox(width: LedgerSpace.xxs),
                  Flexible(child: name),
                ],
              )
            : Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  icon,
                  SizedBox(height: dense ? 0 : LedgerSpace.xxs),
                  Flexible(child: name),
                ],
              ),
      ),
    );
  }
}

class _EntryChildList extends StatefulWidget {
  const _EntryChildList({
    super.key,
    required this.extent,
    required this.count,
    required this.selectedIndex,
    required this.builder,
  });

  final double extent;
  final int count;
  final int selectedIndex;
  final IndexedWidgetBuilder builder;

  @override
  State<_EntryChildList> createState() => _EntryChildListState();
}

class _EntryChildListState extends State<_EntryChildList> {
  late final ScrollController _scroll;

  @override
  void initState() {
    super.initState();
    _scroll = ScrollController(
      initialScrollOffset:
          math.max(0, widget.selectedIndex - 1) * widget.extent,
    );
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, bounds) => MediaQuery.removePadding(
      context: context,
      removeTop: true,
      removeBottom: true,
      child: RawScrollbar(
        controller: _scroll,
        thumbVisibility: widget.count * widget.extent > bounds.maxWidth,
        interactive: false,
        thumbColor: context.tones.line,
        thickness: 2,
        radius: const Radius.circular(2),
        child: ListView.builder(
          controller: _scroll,
          scrollDirection: Axis.horizontal,
          itemExtent: widget.extent,
          itemCount: widget.count,
          itemBuilder: widget.builder,
        ),
      ),
    ),
  );
}
