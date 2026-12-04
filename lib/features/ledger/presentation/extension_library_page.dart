import 'package:accounting/core/money/money.dart';
import 'package:accounting/features/ledger/presentation/entry_context_menu.dart';
import 'package:accounting/features/ledger/presentation/ledger_details_route.dart';
import 'package:accounting/design_system/components.dart';
import 'package:accounting/design_system/settings_controls.dart';
import 'package:accounting/design_system/ledger_dialog.dart';
import 'package:accounting/design_system/ledger_glyphs.dart';
import 'package:accounting/design_system/motion_section.dart';
import 'package:accounting/design_system/tokens.dart';
import 'package:accounting/features/ledger/application/entry_editor.dart';
import 'package:accounting/features/ledger/application/extension_actions.dart';
import 'package:accounting/features/ledger/application/ledger_view_models.dart';
import 'package:accounting/features/ledger/application/management_view_models.dart';
import 'package:accounting/features/ledger/domain/ledger.dart';
import 'package:accounting/features/ledger/domain/ledger_extensions.dart';
import 'package:accounting/features/ledger/domain/ledger_management.dart';
import 'package:accounting/features/ledger/presentation/entry_reimbursement.dart';
import 'package:accounting/features/ledger/presentation/ledger_date_picker.dart';
import 'package:accounting/features/ledger/presentation/ledger_format.dart';
import 'package:accounting/features/ledger/presentation/ledger_pages.dart';
import 'package:accounting/features/ledger/presentation/management_components.dart';
import 'package:accounting/l10n/generated/app_localizations.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

enum ExtensionLibrary { templates, recurring, reimbursements }

class ExtensionLibraryPage extends ConsumerWidget {
  const ExtensionLibraryPage(this.library, {super.key});
  final ExtensionLibrary library;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.strings;
    final catalog = ledgerCatalogProvider(strings.localeName);
    final title = switch (library) {
      ExtensionLibrary.templates => strings.entryTemplates,
      ExtensionLibrary.recurring => strings.recurringEntries,
      ExtensionLibrary.reimbursements => strings.reimbursements,
    };
    return LedgerScroll(
      heading: PageHeading(title: title, onBack: () => ledgerBack(context)),
      children: [
        LedgerResult(
          value: ref.watch(catalog),
          retry: () => ref.invalidate(catalog),
          builder: (catalog) => switch (library) {
            ExtensionLibrary.templates => _templates(
              context,
              ref,
              catalog.book.id,
            ),
            ExtensionLibrary.recurring => _rules(context, ref, catalog.book.id),
            ExtensionLibrary.reimbursements => _claims(
              context,
              ref,
              catalog.book.id,
            ),
          },
        ),
      ],
    );
  }

  Widget _templates(BuildContext context, WidgetRef ref, String book) {
    final strings = context.strings;
    final provider = templatesProvider(book);
    return LedgerResult(
      value: ref.watch(provider),
      retry: () => ref.invalidate(provider),
      builder: (items) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LedgerStatus(items.isEmpty ? strings.noTemplates : null),
          for (final item in items)
            LedgerOption(
              key: ValueKey(item.id),
              title: item.name,
              subtitle: _amount(context, strings, item.entry),
              glyph: LedgerGlyphs.book,
              onPressed: () => _templateOptions(context, ref, book, item),
            ),
        ],
      ),
    );
  }

  Future<void> _templateOptions(
    BuildContext context,
    WidgetRef ref,
    String book,
    StoredEntryPreset item,
  ) async {
    final strings = context.strings;
    final actions = ref.read(extensionActionsProvider);
    final choice = await selectLedgerOption(context, item.name, [
      (true, strings.newRecurring),
      (false, strings.deleteEntry),
    ]);
    if (!context.mounted || choice == null) return;
    if (choice) {
      await editRecurringRule(
        context,
        actions,
        book,
        item.entry,
        name: item.name,
      );
    } else {
      await showManagementForm(
        context,
        strings.deleteEntry,
        (_, _) => [Text(item.name)],
        () => actions.removeTemplate(book, item.id),
      );
    }
  }

  Widget _rules(BuildContext context, WidgetRef ref, String book) {
    final strings = context.strings;
    final provider = recurringRulesProvider(book);
    final templates = ref.watch(templatesProvider(book)).value ?? [];
    final actions = ref.read(extensionActionsProvider);
    return LedgerResult(
      value: ref.watch(provider),
      retry: () => ref.invalidate(provider),
      builder: (rules) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(strings.recurringHint),
          LedgerStatus(
            ref.watch(recurringScheduleProblemProvider)
                ? strings.recurringScheduleProblem
                : null,
          ),
          const SizedBox(height: LedgerSpace.sm),
          if (templates.isNotEmpty)
            LedgerButton(
              label: strings.recurringFromTemplate,
              onPressed: () async {
                final item = await selectLedgerOption(
                  context,
                  strings.entryTemplates,
                  templates.map((item) => (item, item.name)),
                );
                if (context.mounted && item != null) {
                  await editRecurringRule(
                    context,
                    actions,
                    book,
                    item.entry,
                    name: item.name,
                  );
                }
              },
            ),
          LedgerSection(
            child: rules.isEmpty
                ? Text(strings.noRecurring)
                : LedgerButton(
                    label: strings.runRecurring,
                    onPressed: () => showManagementForm(
                      context,
                      strings.runRecurring,
                      (_, _) => [Text(strings.recurringHint)],
                      () => actions.runRecurring(),
                    ),
                  ),
          ),
          for (final rule in rules)
            LedgerOption(
              key: ValueKey(rule.id),
              title: rule.name,
              subtitle: [
                _amount(context, strings, rule.entry),
                _interval(strings, rule.interval),
                if (!rule.enabled)
                  strings.recurringPaused
                else if (rule.blocked)
                  strings.recurringBlocked
                else
                  ledgerDate(rule.next),
              ].join(' · '),
              glyph: LedgerGlyphs.calendar,
              onPressed: () => editRecurringRule(
                context,
                actions,
                book,
                rule.entry,
                previous: rule,
              ),
            ),
        ],
      ),
    );
  }

  Widget _claims(BuildContext context, WidgetRef ref, String book) {
    final strings = context.strings;
    final provider = reimbursementsProvider(book);
    return LedgerResult(
      value: ref.watch(provider),
      retry: () => ref.invalidate(provider),
      builder: (items) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LedgerStatus(items.isEmpty ? strings.noReimbursements : null),
          for (final item in items)
            LedgerOption(
              key: ValueKey(item.bill.id),
              title: item.bill.memo ?? ledgerDate(item.bill.occurredAt),
              subtitle: [
                if (item.bill.memo != null) ledgerDate(item.bill.occurredAt),
                reimbursementLabel(strings, item),
              ].join(' · '),
              glyph: LedgerGlyphs.wallet,
              titleFlex: 3,
              adaptiveTrailing: Align(
                alignment: AlignmentDirectional.centerEnd,
                child: LedgerMotionAmount(
                  visibleLedgerMoney(
                    context,
                    item.bill.plan.postings.first.currency,
                    BigInt.from(item.remainingMinor),
                    strings.localeName,
                  ),
                  style: LedgerType.amount(context.tones.ink),
                  textAlign: TextAlign.end,
                  animate: false,
                ),
              ),
              onOpen: (origin) {
                final posting = item.bill.plan.postings.first;
                openLedgerDetails(
                  context,
                  item.bill.id,
                  origin,
                  preview: (
                    title: strings.expense,
                    glyph: LedgerGlyphs.wallet,
                    tint: null,
                    amount: Money(posting.currency, posting.minor),
                    kind: item.bill.plan.kind,
                  ),
                );
              },
              onContextMenu: (anchor, press) =>
                  showEntryContextMenu(anchor, item.bill.id, press),
            ),
        ],
      ),
    );
  }
}

String _amount(
  BuildContext context,
  AppLocalizations strings,
  EntryBlueprint entry,
) =>
    '${ledgerKind(strings, entry.kind)} · ${visibleLedgerMoney(context, entry.account.amount.currency, BigInt.from(entry.account.amount.minor), strings.localeName)}';

String _interval(AppLocalizations strings, RecurringInterval interval) =>
    switch (interval) {
      RecurringInterval.daily => strings.repeatDaily,
      RecurringInterval.weekly => strings.repeatWeekly,
      RecurringInterval.monthly => strings.repeatMonthly,
      RecurringInterval.yearly => strings.repeatYearly,
    };

Future<void> editRecurringRule(
  BuildContext context,
  ExtensionActions actions,
  String book,
  EntryBlueprint entry, {
  String? name,
  RecurringRule? previous,
}) async {
  final strings = context.strings;
  var title =
      previous?.name ?? name ?? entry.memo ?? ledgerKind(strings, entry.kind);
  var next =
      previous?.next ??
      occurrenceAt(DateTime.now(), RecurringInterval.monthly, 1);
  var enabled = previous?.enabled ?? true;
  var remind = previous?.remind ?? false;
  var interval = previous?.interval ?? RecurringInterval.monthly;
  var blueprint = entry;
  await showManagementForm(
    context,
    previous == null ? strings.newRecurring : strings.editRecurring,
    (dialog, redraw) => [
      Text(_amount(context, strings, entry)),
      LedgerTextField(
        label: strings.nameLabel,
        initial: title,
        onChanged: (text) => title = text,
      ),
      if (previous != null)
        _RecurringReferences(
          book: book,
          entry: blueprint,
          onChanged: (value) => redraw(() => blueprint = value),
        ),
      LedgerButton(
        label: _interval(strings, interval),
        onPressed: () async {
          final selected = await selectLedgerOption(
            dialog,
            strings.recurringEntries,
            RecurringInterval.values.map(
              (value) => (value, _interval(strings, value)),
            ),
          );
          if (dialog.mounted && selected != null) {
            redraw(() => interval = selected);
          }
        },
      ),
      LedgerButton(
        label: '${strings.recurringNext} · ${ledgerDate(next)}',
        onPressed: () async {
          final value = await pickLedgerDateTime(
            dialog,
            next,
            title: strings.recurringNext,
          );
          if (dialog.mounted && value != null) redraw(() => next = value);
        },
      ),
      Wrap(
        spacing: LedgerSpace.xs,
        runSpacing: LedgerSpace.xs,
        children: [
          LedgerSwitch(
            strings.recurringEnabled,
            value: enabled,
            onChanged: (value) => redraw(() => enabled = value),
          ),
          LedgerSwitch(
            strings.recurringNotify,
            value: remind,
            onChanged: (value) => redraw(() => remind = value),
          ),
        ],
      ),
      Text(strings.recurringHint),
      if (previous != null)
        LedgerButton(
          label: strings.deleteEntry,
          danger: true,
          onPressed: () async {
            final done = await showManagementForm(
              dialog,
              strings.deleteEntry,
              (_, _) => [Text(previous.name)],
              () => actions.removeRecurring(book, previous.id),
              danger: true,
            );
            if (done && dialog.mounted) Navigator.of(dialog).pop(true);
          },
        ),
    ],
    () => actions.saveRecurring(
      name: title,
      book: book,
      entry: blueprint,
      interval: interval,
      next: next,
      enabled: enabled,
      remind: remind,
      previous: previous,
    ),
  );
}

class _RecurringReferences extends ConsumerWidget {
  const _RecurringReferences({
    required this.book,
    required this.entry,
    required this.onChanged,
  });

  final String book;
  final EntryBlueprint entry;
  final ValueChanged<EntryBlueprint> onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final request = catalogForBookProvider(book);
    return LedgerResult(
      value: ref.watch(request),
      retry: () => ref.invalidate(request),
      builder: (catalog) {
        final strings = context.strings;
        final account = entry.account;
        final wallets = catalog.walletProfiles.values.where(
          (wallet) =>
              !wallet.archived &&
              wallet.account.currency == account.amount.currency,
        );
        final kind = entry.kind == TransactionKind.expense
            ? CategoryKind.expense
            : CategoryKind.income;
        final categories = catalog.categoryProfiles.values.where(
          (profile) =>
              profile.category.kind == kind &&
              !profile.archived &&
              catalog.categoryProfiles[profile.parentId]?.archived != true,
        );
        final walletIds = wallets.map((wallet) => wallet.account.id).toSet();
        final categoryIds = categories
            .map((profile) => profile.category.id)
            .toSet();
        final invalidAccount = !walletIds.contains(account.accountId);
        final invalidCategory = entry.allocations.any(
          (split) => !categoryIds.contains(split.categoryId),
        );
        String categoryName(CategoryProfile? profile) {
          if (profile == null) return strings.chooseCategory;
          final parent = catalog.categories[profile.parentId];
          return [
            if (parent != null) parent.name,
            profile.category.name,
          ].join(' / ');
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (invalidAccount || invalidCategory)
              LedgerFormError(strings.recurringBlocked),
            LedgerOption(
              title: strings.wallet,
              subtitle:
                  catalog.walletProfiles[account.accountId]?.account.name ??
                  strings.chooseAccount,
              glyph: LedgerGlyphs.wallet,
              onPressed: wallets.isEmpty
                  ? null
                  : () async {
                      final id = await selectLedgerOption(
                        context,
                        strings.chooseAccount,
                        wallets.map(
                          (wallet) => (wallet.account.id, wallet.account.name),
                        ),
                      );
                      if (!context.mounted || id == null) return;
                      onChanged(
                        EntryBlueprint(
                          kind: entry.kind,
                          account: AccountAmount(
                            id,
                            account.amount,
                            rate: account.rate,
                          ),
                          allocations: entry.allocations,
                          memo: entry.memo,
                        ),
                      );
                    },
            ),
            for (final (index, split) in entry.allocations.indexed)
              LedgerOption(
                title: categoryName(catalog.categoryProfiles[split.categoryId]),
                subtitle: entry.allocations.length == 1
                    ? strings.category
                    : visibleLedgerMoney(
                        context,
                        account.amount.currency,
                        BigInt.from(split.minor),
                        strings.localeName,
                      ),
                glyph: LedgerGlyphs.bag,
                onPressed: categories.isEmpty
                    ? null
                    : () async {
                        final used = {
                          for (final (position, other)
                              in entry.allocations.indexed)
                            if (position != index) other.categoryId,
                        };
                        final id = await selectLedgerOption(
                          context,
                          strings.chooseCategory,
                          [
                            for (final profile in categories)
                              if (!used.contains(profile.category.id))
                                (profile.category.id, categoryName(profile)),
                          ],
                        );
                        if (!context.mounted || id == null) return;
                        final replacements = [...entry.allocations];
                        replacements[index] = (
                          categoryId: id,
                          minor: split.minor,
                        );
                        onChanged(
                          EntryBlueprint(
                            kind: entry.kind,
                            account: account,
                            allocations: replacements,
                            memo: entry.memo,
                          ),
                        );
                      },
              ),
          ],
        );
      },
    );
  }
}

class EntryTemplateAction extends ConsumerWidget {
  const EntryTemplateAction({super.key, required this.editor});
  final EntryEditor editor;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items =
        ref.watch(templatesProvider(editor.catalog.book.id)).value ?? [];
    if (items.isEmpty) return const SizedBox.shrink();
    final strings = context.strings;
    return Padding(
      padding: const EdgeInsets.only(bottom: LedgerSpace.xs),
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: LedgerButton(
          label: strings.useTemplate,
          onPressed: editor.busy
              ? null
              : () async {
                  final item = await selectLedgerOption(
                    context,
                    strings.entryTemplates,
                    items.map((item) => (item, item.name)),
                  );
                  if (item == null || !context.mounted) return;
                  await showManagementForm(
                    context,
                    item.name,
                    (dialog, _) => [
                      Text(_amount(dialog, strings, item.entry)),
                      if (editor.hasDraft) Text(strings.templateOverwrite),
                    ],
                    () async => editor.applyTemplate(item.entry),
                  );
                },
        ),
      ),
    );
  }
}

class EntryPresetActions extends ConsumerWidget {
  const EntryPresetActions(this.bill, {super.key});
  final LedgerTransaction bill;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.strings;
    final actions = ref.read(extensionActionsProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LedgerOption(
          title: strings.saveTemplate,
          glyph: LedgerGlyphs.copy,
          onPressed: () async {
            var name = bill.memo ?? ledgerKind(strings, bill.plan.kind);
            await showManagementForm(
              context,
              strings.saveTemplate,
              (_, _) => [
                LedgerTextField(
                  label: strings.nameLabel,
                  initial: name,
                  onChanged: (text) => name = text,
                ),
              ],
              () => actions.saveTemplate(bill, name),
            );
          },
        ),
        const LedgerRule(),
        LedgerOption(
          title: strings.newRecurring,
          glyph: LedgerGlyphs.calendar,
          onPressed: () => editRecurringRule(
            context,
            actions,
            bill.bookId,
            EntryBlueprint.fromBill(bill),
          ),
        ),
      ],
    );
  }
}
