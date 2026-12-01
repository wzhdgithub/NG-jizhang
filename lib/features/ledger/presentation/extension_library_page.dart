import 'package:accounting/design_system/components.dart';
import 'package:accounting/design_system/ledger_dialog.dart';
import 'package:accounting/design_system/ledger_glyphs.dart';
import 'package:accounting/design_system/tokens.dart';
import 'package:accounting/features/ledger/application/entry_editor.dart';
import 'package:accounting/features/ledger/application/extension_actions.dart';
import 'package:accounting/features/ledger/application/ledger_view_models.dart';
import 'package:accounting/features/ledger/domain/ledger.dart';
import 'package:accounting/features/ledger/domain/ledger_extensions.dart';
import 'package:accounting/features/ledger/presentation/entry_reimbursement.dart';
import 'package:accounting/features/ledger/presentation/ledger_date_picker.dart';
import 'package:accounting/features/ledger/presentation/ledger_format.dart';
import 'package:accounting/features/ledger/presentation/ledger_pages.dart';
import 'package:accounting/features/ledger/presentation/management_components.dart';
import 'package:accounting/l10n/generated/app_localizations.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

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
      children: [
        PageHeading(title: title, onBack: () => ledgerBack(context)),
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
          if (items.isEmpty) Text(strings.noTemplates),
          for (final item in items)
            LedgerOption(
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
          if (ref.watch(recurringScheduleProblemProvider))
            Text(strings.recurringScheduleProblem),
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
          if (rules.isEmpty)
            Text(strings.noRecurring)
          else
            LedgerButton(
              label: strings.runRecurring,
              onPressed: () => showManagementForm(
                context,
                strings.runRecurring,
                (_, _) => [Text(strings.recurringHint)],
                () => actions.runRecurring(),
              ),
            ),
          for (final rule in rules)
            LedgerOption(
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
          if (items.isEmpty) Text(strings.noReimbursements),
          for (final item in items)
            LedgerOption(
              title: item.bill.memo ?? ledgerDate(item.bill.occurredAt),
              subtitle:
                  '${reimbursementLabel(strings, item)} · ${visibleLedgerMoney(context, item.bill.plan.postings.first.currency, BigInt.from(item.remainingMinor), strings.localeName)}',
              glyph: LedgerGlyphs.wallet,
              onPressed: () => context.push('/details/${item.bill.id}'),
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
          CheckAction(
            strings.recurringEnabled,
            selected: enabled,
            onChanged: (value) => redraw(() => enabled = value),
          ),
          CheckAction(
            strings.recurringNotify,
            selected: remind,
            onChanged: (value) => redraw(() => remind = value),
          ),
        ],
      ),
      Text(strings.recurringHint),
      if (previous != null)
        LedgerButton(
          label: strings.deleteEntry,
          onPressed: () async {
            final done = await showManagementForm(
              dialog,
              strings.deleteEntry,
              (_, _) => [Text(previous.name)],
              () => actions.removeRecurring(book, previous.id),
            );
            if (done && dialog.mounted) Navigator.of(dialog).pop(true);
          },
        ),
    ],
    () => actions.saveRecurring(
      name: title,
      book: book,
      entry: entry,
      interval: interval,
      next: next,
      enabled: enabled,
      remind: remind,
      previous: previous,
    ),
  );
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
                    (_, _) => [
                      Text(_amount(context, strings, item.entry)),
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
    return Wrap(
      spacing: LedgerSpace.xs,
      runSpacing: LedgerSpace.xs,
      children: [
        LedgerButton(
          label: strings.saveTemplate,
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
        LedgerButton(
          label: strings.newRecurring,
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
