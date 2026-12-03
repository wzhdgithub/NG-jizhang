import 'package:accounting/core/money/money.dart';
import 'package:accounting/design_system/components.dart';
import 'package:accounting/design_system/elastic_card.dart';
import 'package:accounting/design_system/ledger_dialog.dart';
import 'package:accounting/design_system/ledger_glyphs.dart';
import 'package:accounting/design_system/tokens.dart';
import 'package:accounting/features/ledger/application/ledger_view_models.dart';
import 'package:accounting/features/ledger/application/management_view_models.dart';
import 'package:accounting/features/ledger/domain/ledger_management.dart';
import 'package:accounting/features/ledger/presentation/ledger_format.dart';
import 'package:accounting/features/ledger/presentation/ledger_pages.dart';
import 'package:accounting/features/ledger/presentation/management_components.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class BookManagementPage extends ConsumerWidget {
  const BookManagementPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.strings;
    final catalog = ref.watch(ledgerCatalogProvider(strings.localeName));
    final books = ref.watch(bookProfilesProvider);
    final now = DateTime.now();
    final totalsRequest = crossBookTotalsProvider(calendarMonth(now));
    return LedgerScroll(
      children: [
        PageHeading(
          title: strings.manageBooks,
          onBack: () => ledgerBack(context),
          action: LedgerIconButton(
            label: strings.newBook,
            glyph: LedgerGlyphs.add,
            onPressed: () => _edit(context, ref),
          ),
        ),
        LedgerResult(
          value: books,
          retry: () => ref.invalidate(bookProfilesProvider),
          builder: (profiles) => Column(
            children: [
              for (final profile in profiles)
                Padding(
                  key: ValueKey(profile.book.id),
                  padding: const EdgeInsets.only(bottom: LedgerSpace.sm),
                  child: ElasticCard(
                    strength: LedgerMotion.rowCardStrength,
                    child: Row(
                      children: [
                        Expanded(
                          child: LedgerOption(
                            title: profile.book.name,
                            subtitle: [
                              purposeLabel(strings, profile.purpose),
                              profile.book.currency.code,
                              if (catalog.value?.book.id == profile.book.id)
                                strings.activeBook,
                            ].join(' · '),
                            glyph: ledgerSymbol(profile.decoration.symbol),
                            iconColor: ledgerTint(
                              context,
                              profile.decoration.tint,
                            ),
                            onPressed: () async {
                              final action = ref.read(
                                managementActionsProvider,
                              );
                              if (await showManagementForm(
                                    context,
                                    profile.book.name,
                                    (context, _) => [Text(strings.activeBook)],
                                    () => action.selectBook(profile.book.id),
                                  ) &&
                                  context.mounted) {
                                ledgerBack(context);
                              }
                            },
                          ),
                        ),
                        const SizedBox(width: LedgerSpace.xs),
                        LedgerButton(
                          label: strings.editBook,
                          onPressed: () => _edit(context, ref, profile),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
        SectionHeading('${strings.crossBookTotals} · ${strings.thisMonth}'),
        LedgerResult(
          value: ref.watch(totalsRequest),
          retry: () => ref.invalidate(totalsRequest),
          builder: (totals) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final item in totals.entries)
                ElasticCard(
                  key: ValueKey(item.key),
                  strength: LedgerMotion.compactCardStrength,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SectionHeading(item.key.code),
                      DetailValue(
                        strings.income,
                        visibleLedgerMoney(
                          context,
                          item.key,
                          item.value.income,
                          strings.localeName,
                        ),
                        animateValue: true,
                        monetary: true,
                      ),
                      DetailValue(
                        strings.expense,
                        visibleLedgerMoney(
                          context,
                          item.key,
                          item.value.expense,
                          strings.localeName,
                        ),
                        animateValue: true,
                        monetary: true,
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _edit(
    BuildContext context,
    WidgetRef ref, [
    BookProfile? profile,
  ]) async {
    final strings = context.strings;
    final actions = ref.read(managementActionsProvider);
    var name = profile?.book.name ?? '';
    var currency = profile?.book.currency ?? Currency('CNY', 2);
    var purpose = profile?.purpose ?? BookPurpose.personal;
    var decoration = profile?.decoration ?? bookDecoration;
    await showManagementForm(
      context,
      profile == null ? strings.newBook : strings.editBook,
      (dialog, redraw) => [
        LedgerTextField(
          label: strings.nameLabel,
          initial: name,
          onChanged: (value) => name = value,
        ),
        LedgerButton(
          label: '${strings.bookPurpose} · ${purposeLabel(strings, purpose)}',
          onPressed: () async {
            final selected = await selectLedgerOption(
              dialog,
              strings.bookPurpose,
              BookPurpose.values.map(
                (item) => (item, purposeLabel(strings, item)),
              ),
            );
            if (dialog.mounted && selected != null) {
              redraw(() => purpose = selected);
            }
          },
        ),
        LedgerButton(
          label: '${strings.bookCurrency} · ${currency.code}',
          onPressed: profile != null
              ? null
              : () async {
                  final selected = await pickCurrency(dialog, currency);
                  if (dialog.mounted && selected != null) {
                    redraw(() => currency = selected);
                  }
                },
        ),
        DecorationFields(
          value: decoration,
          onChanged: (selected) => redraw(() => decoration = selected),
        ),
      ],
      () => actions.saveBook(
        id: profile?.book.id,
        name: name,
        currency: currency,
        purpose: purpose,
        decoration: decoration,
        language: strings.localeName,
      ),
    );
  }
}
