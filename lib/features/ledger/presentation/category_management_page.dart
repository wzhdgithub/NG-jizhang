import 'package:accounting/design_system/components.dart';
import 'package:accounting/design_system/settings_controls.dart';
import 'package:accounting/design_system/ledger_dialog.dart';
import 'package:accounting/design_system/ledger_glyphs.dart';
import 'package:accounting/design_system/motion_section.dart';
import 'package:accounting/design_system/tokens.dart';
import 'package:accounting/features/ledger/application/ledger_view_models.dart';
import 'package:accounting/features/ledger/application/management_view_models.dart';
import 'package:accounting/features/ledger/data/drift_ledger_repository.dart';
import 'package:accounting/features/ledger/domain/ledger.dart';
import 'package:accounting/features/ledger/domain/ledger_management.dart';
import 'package:accounting/features/ledger/presentation/ledger_pages.dart';
import 'package:accounting/features/ledger/presentation/management_components.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class CategoryManagementPage extends ConsumerStatefulWidget {
  const CategoryManagementPage({super.key});

  @override
  ConsumerState<CategoryManagementPage> createState() =>
      _CategoryManagementState();
}

class _CategoryManagementState extends ConsumerState<CategoryManagementPage> {
  var _kind = CategoryKind.expense;
  ({String bookId, int count})? _supplemented;

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final provider = ledgerCatalogProvider(strings.localeName);
    final value = ref.watch(provider);
    return LedgerScroll(
      children: [
        PageHeading(
          title: strings.manageCategories,
          eyebrow: value.value?.book.name,
          onBack: () => ledgerBack(context),
          action: value.value == null
              ? null
              : LedgerIconButton(
                  glyph: LedgerGlyphs.add,
                  label: strings.newCategory,
                  onPressed: () => _form(value.value!),
                ),
        ),
        LedgerSegments(
          values: [
            (CategoryKind.expense, strings.expense),
            (CategoryKind.income, strings.income),
          ],
          value: _kind,
          onChanged: (kind) => setState(() => _kind = kind),
        ),
        const SizedBox(height: LedgerSpace.sm),
        LedgerResult(
          value: value,
          retry: () => ref.invalidate(provider),
          builder: (catalog) {
            final profiles = catalog.categoryProfiles.values
                .where((item) => item.category.kind == _kind)
                .toList();
            final result = _supplemented;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                LedgerButton(
                  label: strings.addCategoryPresets,
                  onPressed: () => _supplement(catalog),
                ),
                LedgerStatus(
                  result == null || result.bookId != catalog.book.id
                      ? null
                      : result.count == 0
                      ? strings.categoryPresetsCurrent
                      : strings.categoryPresetsAdded(result.count),
                  style: LedgerType.label(context.tones.muted),
                ),
                const SizedBox(height: LedgerSpace.sm),
                LedgerSection(
                  child: LedgerMotionSwap(
                    key: ValueKey(catalog.book.id),
                    alignment: AlignmentDirectional.topStart,
                    offset: Offset(
                      0,
                      _kind == CategoryKind.income ? .018 : -.018,
                    ),
                    child: Column(
                      key: ValueKey((catalog.book.id, _kind)),
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final root in profiles.where(
                          (item) => item.parentId == null,
                        )) ...[
                          _row(catalog, root),
                          for (final child in profiles.where(
                            (item) => item.parentId == root.category.id,
                          ))
                            Padding(
                              key: ValueKey(child.category.id),
                              padding: const EdgeInsetsDirectional.only(
                                start: LedgerSpace.lg,
                              ),
                              child: _row(catalog, child),
                            ),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ],
    );
  }

  Future<void> _supplement(LedgerCatalog catalog) async {
    final strings = context.strings;
    final actions = ref.read(managementActionsProvider);
    var count = 0;
    final done = await showManagementForm(
      context,
      strings.addCategoryPresets,
      (_, _) => [Text(strings.addCategoryPresetsPrompt(catalog.book.name))],
      () async {
        count = await actions.addCategoryPresets(
          catalog.book.id,
          strings.localeName,
        );
      },
    );
    if (mounted && done) {
      setState(() => _supplemented = (bookId: catalog.book.id, count: count));
    }
  }

  Widget _row(LedgerCatalog catalog, CategoryProfile item) {
    final strings = context.strings;
    final label = [
      if (item.mergedId != null)
        '${strings.mergedCategory} · ${catalog.categories[item.mergedId]?.name ?? ''}'
      else if (item.archived)
        strings.archivedItem,
      if (item.hidden) strings.hiddenCategory,
    ];
    return Column(
      key: ValueKey(item.category.id),
      children: [
        LedgerOption(
          title: item.category.name,
          subtitle: label.isEmpty ? null : label.join(' · '),
          glyph: ledgerSymbol(item.decoration.symbol),
          iconColor: ledgerTint(context, item.decoration.tint),
          onPressed: item.mergedId != null ? null : () => _form(catalog, item),
        ),
        const LedgerRule(),
      ],
    );
  }

  Future<void> _form(LedgerCatalog catalog, [CategoryProfile? item]) async {
    final strings = context.strings;
    final actions = ref.read(managementActionsProvider);
    final kind = item?.category.kind ?? _kind;
    var name = item?.category.name ?? '';
    var parent = item?.parentId ?? '';
    var position = (item?.position ?? 0).toString();
    var hidden = item?.hidden ?? false;
    var archived = item?.archived ?? false;
    var decoration =
        item?.decoration ??
        (kind == CategoryKind.expense ? expenseDecoration : incomeDecoration);
    final profiles = catalog.categoryProfiles.values;
    final choices = profiles
        .where(
          (profile) =>
              profile.category.id != item?.category.id &&
              profile.category.kind == kind &&
              profile.parentId == null &&
              !profile.archived,
        )
        .toList();
    final canSetParent =
        item == null ||
        !profiles.any((profile) => profile.parentId == item.category.id);
    final targets = item == null
        ? const <CategoryProfile>[]
        : profiles
              .where(
                (profile) =>
                    profile.category.id != item.category.id &&
                    profile.category.kind == kind &&
                    !profile.archived &&
                    profile.parentId != item.category.id &&
                    (canSetParent || profile.parentId == null),
              )
              .toList();
    await showManagementForm(
      context,
      item == null ? strings.newCategory : strings.editCategory,
      (dialog, redraw) => [
        LedgerTextField(
          label: strings.nameLabel,
          initial: name,
          onChanged: (value) => name = value,
        ),
        if (canSetParent)
          LedgerButton(
            label:
                '${strings.parentCategory} · ${catalog.categories[parent]?.name ?? strings.topCategory}',
            onPressed: () async {
              final value = await selectLedgerOption<String>(
                dialog,
                strings.parentCategory,
                [
                  ('', strings.topCategory),
                  for (final choice in choices)
                    (choice.category.id, choice.category.name),
                ],
              );
              if (dialog.mounted && value != null) redraw(() => parent = value);
            },
          ),
        LedgerTextField(
          label: strings.sortPosition,
          initial: position,
          onChanged: (value) => position = value,
          keyboard: const TextInputType.numberWithOptions(signed: true),
        ),
        DecorationFields(
          value: decoration,
          onChanged: (value) => redraw(() => decoration = value),
        ),
        Wrap(
          spacing: LedgerSpace.xs,
          runSpacing: LedgerSpace.xs,
          children: [
            LedgerSwitch(
              strings.hiddenCategory,
              value: hidden,
              onChanged: (value) => redraw(() => hidden = value),
            ),
            LedgerSwitch(
              strings.archiveItem,
              value: archived,
              onChanged: (value) => redraw(() => archived = value),
            ),
          ],
        ),
        if (item != null)
          LedgerButton(
            label: strings.deleteCategory,
            danger: true,
            onPressed: () async {
              final done = await showManagementForm(
                dialog,
                strings.deleteCategory,
                (context, _) => [Text(strings.deleteCatalogPrompt)],
                () => actions.removeCategory(catalog.book.id, item.category.id),
                danger: true,
              );
              if (done && dialog.mounted) Navigator.of(dialog).pop();
            },
          ),
        if (item != null && targets.isNotEmpty)
          LedgerButton(
            label: strings.mergeCategory,
            onPressed: () async {
              final target = await selectLedgerOption(
                dialog,
                strings.mergeDestination,
                targets.map(
                  (target) => (target.category.id, target.category.name),
                ),
              );
              if (!dialog.mounted || target == null) return;
              final merged = await showManagementForm(
                dialog,
                strings.mergeCategory,
                (context, _) => [Text(strings.archivePrompt)],
                () => actions.merge(catalog.book.id, item.category.id, target),
              );
              if (merged && dialog.mounted) Navigator.of(dialog).pop();
            },
          ),
      ],
      () => actions.saveCategory(
        bookId: catalog.book.id,
        id: item?.category.id,
        name: name,
        kind: kind,
        parentId: parent.isEmpty ? null : parent,
        position: int.parse(position.trim()),
        hidden: hidden,
        archived: archived,
        decoration: decoration,
      ),
    );
  }
}
