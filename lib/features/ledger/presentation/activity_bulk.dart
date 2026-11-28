import 'package:accounting/design_system/components.dart';
import 'package:accounting/design_system/ledger_dialog.dart';
import 'package:accounting/features/ledger/application/management_view_models.dart';
import 'package:accounting/features/ledger/data/drift_ledger_repository.dart';
import 'package:accounting/features/ledger/domain/ledger_management.dart';
import 'package:accounting/features/ledger/presentation/ledger_date_picker.dart';
import 'package:accounting/features/ledger/presentation/ledger_format.dart';
import 'package:accounting/features/ledger/presentation/management_components.dart';
import 'package:flutter/widgets.dart';

enum _Bulk { delete, memo, date, category, account, move }

Future<bool> applyBulkActivity(
  BuildContext context,
  LedgerCatalog catalog,
  List<BookProfile> books,
  Iterable<ActivityHit> matches,
  ManagementActions actions,
) async {
  final strings = context.strings;
  final hits = matches.toList();
  final entries = [
    for (final item in hits)
      (id: item.entry.cursor.id, version: item.entry.version),
  ];
  final destinations = books
      .where(
        (profile) => hits.every(
          (item) =>
              profile.book.id != item.bookId &&
              profile.book.currency == item.bookCurrency,
        ),
      )
      .toList();
  final catalogOnly = hits.every((item) => item.bookId == catalog.book.id);
  final choice = await selectLedgerOption(context, strings.bulkMode, [
    (_Bulk.memo, strings.bulkMemo),
    (_Bulk.date, strings.bulkDate),
    if (catalogOnly) ...[
      (_Bulk.category, strings.bulkCategory),
      (_Bulk.account, strings.bulkWallet),
    ],
    (_Bulk.move, strings.moveEntries),
    (_Bulk.delete, strings.deleteEntry),
  ]);
  if (!context.mounted || choice == null) return false;
  switch (choice) {
    case _Bulk.delete:
      return showManagementForm(
        context,
        strings.deleteEntry,
        (context, _) => [Text(strings.bulkDeletePrompt)],
        () => actions.batchRemove(entries),
      );
    case _Bulk.memo:
      var memo = '';
      return showManagementForm(
        context,
        strings.bulkMemo,
        (context, _) => [
          LedgerTextField(
            label: strings.note,
            initial: memo,
            onChanged: (next) => memo = next,
            multiline: true,
          ),
        ],
        () => actions.batchEdit(entries, memo: memo),
      );
    case _Bulk.date:
      final selected = await pickLedgerDateTime(
        context,
        DateTime.now(),
        title: strings.bulkDate,
      );
      if (selected == null || !context.mounted) return false;
      return showManagementForm(
        context,
        strings.bulkDate,
        (context, _) => [Text(ledgerDate(selected))],
        () => actions.batchEdit(entries, date: selected),
      );
    case _Bulk.category:
      final category = await selectLedgerOption(context, strings.bulkCategory, [
        for (final item in catalog.categoryProfiles.values)
          if (!item.archived && !item.hidden)
            (item.category.id, item.category.name),
      ]);
      if (category == null || !context.mounted) return false;
      return showManagementForm(
        context,
        strings.bulkCategory,
        (context, _) => [Text(catalog.categories[category]!.name)],
        () => actions.batchEdit(entries, category: category),
      );
    case _Bulk.account:
      final account = await selectLedgerOption(context, strings.bulkWallet, [
        for (final item in catalog.walletProfiles.values)
          if (!item.archived) (item.account.id, item.account.name),
      ]);
      if (account == null || !context.mounted) return false;
      return showManagementForm(
        context,
        strings.bulkWallet,
        (context, _) => [Text(catalog.walletProfiles[account]!.account.name)],
        () => actions.batchEdit(entries, wallet: account),
      );
    case _Bulk.move:
      if (destinations.isEmpty) {
        await showLedgerDialog<void>(
          context,
          title: strings.moveEntries,
          body: (_) => Text(strings.noCompatibleBooks),
        );
        return false;
      }
      final target = await selectLedgerOption(
        context,
        strings.moveEntries,
        destinations.map((item) => (item.book.id, item.book.name)),
      );
      if (target == null || !context.mounted) return false;
      return showManagementForm(
        context,
        strings.moveEntries,
        (context, _) => [Text(strings.moveEntriesPrompt)],
        () => actions.move(entries, target),
      );
  }
}
