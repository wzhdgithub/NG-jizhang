import 'package:accounting/design_system/components.dart';
import 'package:accounting/design_system/settings_controls.dart';
import 'package:accounting/design_system/ledger_dialog.dart';
import 'package:accounting/design_system/ledger_glyphs.dart';
import 'package:accounting/design_system/motion_section.dart';
import 'package:accounting/design_system/tokens.dart';
import 'package:accounting/features/ledger/application/ledger_view_models.dart';
import 'package:accounting/features/ledger/application/management_view_models.dart';
import 'package:accounting/features/ledger/domain/ledger.dart';
import 'package:accounting/features/ledger/domain/ledger_management.dart';
import 'package:accounting/features/ledger/presentation/ledger_pages.dart';
import 'package:accounting/features/ledger/presentation/management_components.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class TagManagementPage extends ConsumerWidget {
  const TagManagementPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.strings;
    final provider = ledgerCatalogProvider(strings.localeName);
    final catalog = ref.watch(provider);
    final book = catalog.value?.book;
    final tagsRequest = book == null ? null : bookTagsProvider(book.id);
    final values = tagsRequest == null ? null : ref.watch(tagsRequest);
    return LedgerScroll(
      children: [
        PageHeading(
          title: strings.manageTags,
          eyebrow: book?.name,
          onBack: () => ledgerBack(context),
          action: book == null
              ? null
              : LedgerIconButton(
                  label: strings.newTag,
                  glyph: LedgerGlyphs.add,
                  onPressed: () => _edit(context, ref, book.id),
                ),
        ),
        LedgerResult(
          value: catalog,
          retry: () => ref.invalidate(provider),
          builder: (catalog) {
            return LedgerResult(
              value: values!,
              retry: () => ref.invalidate(tagsRequest!),
              builder: (tags) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  LedgerStatus(tags.isEmpty ? strings.noTags : null),
                  for (final tag in tags) ...[
                    LedgerOption(
                      key: ValueKey(tag.id),
                      title: tag.name,
                      subtitle: tag.archived ? strings.archivedItem : null,
                      glyph: LedgerGlyphs.book,
                      onPressed: () => _edit(context, ref, tag.bookId, tag),
                    ),
                    const LedgerRule(),
                  ],
                ],
              ),
            );
          },
        ),
      ],
    );
  }

  Future<void> _edit(
    BuildContext context,
    WidgetRef ref,
    String bookId, [
    LedgerTag? tag,
  ]) async {
    final strings = context.strings;
    final actions = ref.read(managementActionsProvider);
    var name = tag?.name ?? '';
    var archived = tag?.archived ?? false;
    await showManagementForm(
      context,
      tag == null ? strings.newTag : strings.editTag,
      (dialog, redraw) => [
        LedgerTextField(
          label: strings.nameLabel,
          initial: name,
          onChanged: (text) => name = text,
        ),
        if (tag != null) ...[
          LedgerSwitch(
            strings.archiveItem,
            value: archived,
            onChanged: (value) => redraw(() => archived = value),
          ),
          LedgerButton(
            label: strings.deleteTag,
            danger: true,
            onPressed: () async {
              final done = await showManagementForm(
                dialog,
                strings.deleteTag,
                (context, _) => [Text(strings.deleteCatalogPrompt)],
                () => actions.removeTag(bookId, tag.id),
                danger: true,
              );
              if (done && dialog.mounted) Navigator.of(dialog).pop();
            },
          ),
        ],
      ],
      () => actions.saveTag(bookId, name, id: tag?.id, archived: archived),
    );
  }
}

class EntryTagSection extends ConsumerWidget {
  const EntryTagSection(this.entry, {super.key});
  final LedgerTransaction entry;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.strings;
    final saved = ref.watch(entryTagsProvider(entry.id));
    final bookTags = ref.watch(bookTagsProvider(entry.bookId));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (saved.value case final selected? when selected.isNotEmpty) ...[
          SectionHeading(strings.tagsLabel),
          Wrap(
            spacing: LedgerSpace.xs,
            runSpacing: LedgerSpace.xs,
            children: [
              for (final tag in selected)
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: context.tones.highlight,
                    borderRadius: LedgerSpace.pill,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: LedgerSpace.sm,
                      vertical: LedgerSpace.xxs,
                    ),
                    child: Text(
                      tag.name,
                      style: LedgerType.label(context.tones.ink),
                    ),
                  ),
                ),
            ],
          ),
        ],
        if (entry.deletedAt == null &&
            bookTags.value?.isNotEmpty == true &&
            saved.hasValue)
          Padding(
            padding: const EdgeInsets.only(top: LedgerSpace.sm),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: LedgerButton(
                label: strings.editTags,
                onPressed: () =>
                    _select(context, ref, saved.value!, bookTags.value!),
              ),
            ),
          ),
      ],
    );
  }

  Future<void> _select(
    BuildContext context,
    WidgetRef ref,
    List<LedgerTag> current,
    List<LedgerTag> available,
  ) async {
    final strings = context.strings;
    final actions = ref.read(managementActionsProvider);
    final ids = current.map((tag) => tag.id).toSet();
    final allowed = available
        .where((tag) => !tag.archived || ids.contains(tag.id))
        .toList();
    await showManagementForm(
      context,
      strings.editTags,
      (dialog, redraw) => [
        if (allowed.isEmpty) Text(strings.noTags),
        for (final tag in allowed)
          LedgerCheckbox(
            tag.archived ? '${tag.name} · ${strings.archivedItem}' : tag.name,
            value: ids.contains(tag.id),
            onChanged: (value) => redraw(() {
              if (value) {
                ids.add(tag.id);
              } else {
                ids.remove(tag.id);
              }
            }),
          ),
      ],
      () => actions.setTags((id: entry.id, version: entry.version), ids),
    );
  }
}
