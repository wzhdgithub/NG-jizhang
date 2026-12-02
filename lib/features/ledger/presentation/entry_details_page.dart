import 'package:accounting/design_system/components.dart';
import 'package:accounting/design_system/ledger_dialog.dart';
import 'package:accounting/design_system/ledger_glyphs.dart';
import 'package:accounting/design_system/tokens.dart';
import 'package:accounting/features/ledger/application/ledger_view_models.dart';
import 'package:accounting/features/ledger/application/management_view_models.dart';
import 'package:accounting/features/ledger/data/drift_ledger_repository.dart';
import 'package:accounting/features/ledger/domain/ledger.dart';
import 'package:accounting/features/ledger/presentation/ledger_format.dart';
import 'package:accounting/features/ledger/presentation/entry_attachments.dart';
import 'package:accounting/features/ledger/presentation/entry_reimbursement.dart';
import 'package:accounting/features/ledger/presentation/extension_library_page.dart';
import 'package:accounting/features/ledger/presentation/ledger_pages.dart';
import 'package:accounting/features/ledger/presentation/management_components.dart';
import 'package:accounting/features/ledger/presentation/tag_management_page.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

class LiveEntryDetailsPage extends ConsumerStatefulWidget {
  const LiveEntryDetailsPage({super.key, required this.id});
  final String id;

  @override
  ConsumerState<LiveEntryDetailsPage> createState() => _LiveEntryDetailsState();
}

class _LiveEntryDetailsState extends ConsumerState<LiveEntryDetailsPage> {
  bool _busy = false;
  bool _canUndo = false;
  String? _message;

  Future<void> _change(LedgerTransaction entry, {required bool restore}) async {
    if (_busy) return;
    final strings = context.strings;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      if (!restore &&
          !await confirmLedgerAction(
            context,
            strings.deleteConfirm,
            strings.deleteEntry,
          )) {
        return;
      }
      if (!mounted) return;
      final actions = ref.read(entryActionsProvider);
      if (restore) {
        await actions.restore(entry);
      } else {
        await actions.remove(entry);
      }
      if (!mounted) return;
      setState(() {
        _canUndo = !restore;
        _message = restore ? strings.entryRestored : strings.entryDeleted;
      });
    } catch (error) {
      if (mounted) setState(() => _message = managementProblem(strings, error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final provider = ledgerDetailsProvider(widget.id);
    final moved = ref.watch(entryMovedProvider(widget.id)).value ?? false;
    return LedgerScroll(
      heading: PageHeading(
        title: strings.details,
        onBack: () => ledgerBack(context),
        compact: true,
      ),
      children: [
        LedgerResult(
          value: ref.watch(provider),
          retry: () => ref.invalidate(provider),
          builder: (entry) => entry == null
              ? Text(strings.entryMissing)
              : Consumer(
                  builder: (context, ref, _) {
                    final catalogProvider = catalogForBookProvider(
                      entry.bookId,
                    );
                    final refundAvailable =
                        !moved &&
                            entry.deletedAt == null &&
                            entry.plan.kind == TransactionKind.expense
                        ? ref.watch(entryRefundCapacityProvider(entry.id))
                        : null;
                    return LedgerResult(
                      value: ref.watch(catalogProvider),
                      retry: () => ref.invalidate(catalogProvider),
                      builder: (catalog) => _content(
                        entry,
                        catalog,
                        moved: moved,
                        refundAvailable: refundAvailable,
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _content(
    LedgerTransaction entry,
    LedgerCatalog catalog, {
    required bool moved,
    required AsyncValue<bool>? refundAvailable,
  }) {
    final strings = context.strings;
    final colors = context.tones;
    final kind = entry.plan.kind;
    final postings = entry.plan.postings
        .where((posting) => posting.bucket == PostingBucket.account)
        .toList();
    final accountById = {
      for (final account in catalog.accounts) account.id: account,
    };
    final first = postings.firstOrNull;
    final deleted = entry.deletedAt != null;
    final canEdit =
        kind != TransactionKind.opening &&
        kind != TransactionKind.adjustment &&
        entry.source?.type != 'reimbursement';
    String amount(Posting posting) => visibleLedgerMoney(
      context,
      posting.currency,
      BigInt.from(posting.minor).abs(),
      strings.localeName,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          entry.source?.type == 'reimbursement'
              ? strings.reimbursementReceipt
              : ledgerKind(strings, kind),
          style: LedgerType.body(colors.accent),
        ),
        if (first != null) ...[
          const SizedBox(height: LedgerSpace.xs),
          Text(amount(first), style: LedgerType.amount(colors.ink, size: 36)),
        ],
        const SizedBox(height: LedgerSpace.md),
        if (_message != null) ...[
          Semantics(
            liveRegion: true,
            child: Text(_message!, style: LedgerType.body(colors.accent)),
          ),
          const SizedBox(height: LedgerSpace.sm),
        ],
        Wrap(
          spacing: LedgerSpace.sm,
          runSpacing: LedgerSpace.xs,
          children: [
            if (moved)
              Text(strings.movedBill, style: LedgerType.body(colors.muted))
            else if (deleted)
              LedgerButton(
                label: _canUndo ? strings.undoDeletion : strings.restoreEntry,
                primary: true,
                onPressed: _busy ? null : () => _change(entry, restore: true),
              )
            else ...[
              if (canEdit)
                LedgerButton(
                  label: strings.editEntry,
                  primary: true,
                  onPressed: _busy
                      ? null
                      : () => context.push('/edit/${entry.id}'),
                ),
              if (refundAvailable?.value == false)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: LedgerSpace.sm),
                  child: Text(
                    strings.fullyRefunded,
                    style: LedgerType.label(colors.muted),
                  ),
                )
              else if (refundAvailable != null)
                LedgerButton(
                  label: strings.refund,
                  onPressed: _busy || refundAvailable.isLoading
                      ? null
                      : () => context.push('/refund/${entry.id}'),
                ),
              LedgerButton(
                label: strings.deleteEntry,
                onPressed: _busy ? null : () => _change(entry, restore: false),
              ),
            ],
          ],
        ),
        const SizedBox(height: LedgerSpace.md),
        DetailValue(strings.entryTime, ledgerDate(entry.occurredAt)),
        for (var index = 0; index < postings.length; index++) ...[
          DetailValue(
            kind == TransactionKind.transfer
                ? index == 0
                      ? strings.fromAccount
                      : strings.toAccount
                : strings.wallet,
            accountById[postings[index].accountId]?.name ??
                postings[index].currency.code,
          ),
          if (index != 0)
            DetailValue(strings.receivedAmount, amount(postings[index])),
          if (postings[index].rate != null) ...[
            DetailValue(
              strings.bookValue,
              visibleLedgerMoney(
                context,
                catalog.book.currency,
                BigInt.from(postings[index].bookMinor).abs(),
                strings.localeName,
              ),
            ),
            DetailValue(
              strings.exchangeRate,
              '${postings[index].rate!.numerator}/${postings[index].rate!.denominator}',
            ),
          ],
        ],
        if ((entry.memo ?? '').isNotEmpty)
          DetailValue(strings.note, entry.memo!),
        if (entry.plan.allocations.length > 1)
          SectionHeading(strings.splitBreakdown),
        for (final allocation in entry.plan.allocations)
          DetailValue(
            catalog.categories[allocation.categoryId]?.name ?? strings.category,
            first == null
                ? '—'
                : visibleLedgerMoney(
                    context,
                    first.currency,
                    BigInt.from(allocation.minor).abs(),
                    strings.localeName,
                  ),
          ),
        EntryTagSection(entry),
        if (entry.plan.originalId case final String original)
          LedgerOption(
            title: strings.refundOriginal,
            glyph: LedgerGlyphs.book,
            onPressed: () => context.push('/details/$original'),
          ),
        if (kind == TransactionKind.expense && !moved && !deleted)
          EntryReimbursement(entry, catalog),
        if (!moved) EntryAttachments(entry),
        if (!deleted &&
            (kind == TransactionKind.expense || kind == TransactionKind.income))
          EntryPresetActions(entry),
      ],
    );
  }
}
