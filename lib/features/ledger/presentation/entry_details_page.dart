import 'package:accounting/design_system/components.dart';
import 'package:accounting/design_system/ledger_dialog.dart';
import 'package:accounting/design_system/ledger_glyphs.dart';
import 'package:accounting/design_system/motion_section.dart';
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
import 'package:accounting/features/security/presentation/privacy_scope.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:prism_ui/icons/glyph_icon.dart';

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
      LedgerMotion.haptic(context, confirm: true);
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
    final result = ref.watch(provider);
    final moved = ref.watch(entryMovedProvider(widget.id)).value ?? false;
    return LedgerScroll(
      heading: PageHeading(
        title: strings.details,
        onBack: () => ledgerBack(context),
        compact: true,
      ),
      children: [
        LedgerResult(
          value: result,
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
      BigInt.from(entryDisplayMinor(kind, posting.minor)),
      strings.localeName,
    );

    final allocation = entry.plan.allocations.singleOrNull;
    final category = catalog.categories[allocation?.categoryId];
    final profile = catalog.categoryProfiles[allocation?.categoryId];
    final parent = catalog.categories[profile?.parentId];
    final kindLabel = entry.source?.type == 'reimbursement'
        ? strings.reimbursementReceipt
        : ledgerKind(strings, kind);
    final categoryLabel = category == null
        ? kindLabel
        : parent == null
        ? category.name
        : '${parent.name} · ${category.name}';
    final glyph = profile == null
        ? switch (kind) {
            TransactionKind.expense => LedgerGlyphs.bag,
            TransactionKind.income ||
            TransactionKind.refund => LedgerGlyphs.income,
            TransactionKind.transfer => LedgerGlyphs.transfer,
            _ => LedgerGlyphs.book,
          }
        : ledgerSymbol(profile.decoration.symbol);
    final tint = profile == null
        ? colors.accent
        : ledgerTint(context, profile.decoration.tint);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LedgerPanel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: tint.withValues(alpha: .12),
                      borderRadius: LedgerSpace.tile,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(LedgerSpace.xs),
                      child: GlyphIcon(glyph, color: tint, size: 20),
                    ),
                  ),
                  const SizedBox(width: LedgerSpace.xs),
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: Text(
                        categoryLabel,
                        style: LedgerType.section(colors.ink),
                      ),
                    ),
                  ),
                ],
              ),
              if (first != null) ...[
                const SizedBox(height: LedgerSpace.xs),
                LedgerMotionAmount(
                  amount(first),
                  style: LedgerType.amount(
                    colors.ink,
                    size: 36,
                    emphasized: true,
                  ),
                  animate: !AmountPrivacy.hides(context),
                ),
              ],
              Wrap(
                spacing: LedgerSpace.xs,
                children: [
                  if (category != null)
                    Text(kindLabel, style: LedgerType.label(colors.muted)),
                  Text(
                    ledgerDate(entry.occurredAt),
                    style: LedgerType.label(colors.muted),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: LedgerSpace.sm),
        LedgerSection(
          duration: LedgerMotion.quick,
          child: LedgerMotionSwap(
            alignment: AlignmentDirectional.topStart,
            child: _message == null
                ? const SizedBox.shrink()
                : Padding(
                    key: ValueKey(_message),
                    padding: const EdgeInsets.only(bottom: LedgerSpace.sm),
                    child: Semantics(
                      liveRegion: true,
                      child: Text(
                        _message!,
                        style: LedgerType.body(colors.accent),
                      ),
                    ),
                  ),
          ),
        ),
        if (moved)
          LedgerStatus(strings.movedBill, style: LedgerType.body(colors.muted))
        else if (deleted)
          LedgerButton(
            label: _canUndo ? strings.undoDeletion : strings.restoreEntry,
            animateLabel: true,
            primary: true,
            onPressed: _busy ? null : () => _change(entry, restore: true),
          ),
        const SizedBox(height: LedgerSpace.sm),
        LedgerPanel(
          inset: const EdgeInsets.symmetric(
            horizontal: LedgerSpace.md,
            vertical: LedgerSpace.xs,
          ),
          child: Column(
            children: [
              for (var index = 0; index < postings.length; index++) ...[
                DetailValue(
                  kind == TransactionKind.transfer
                      ? index == 0
                            ? strings.fromAccount
                            : strings.toAccount
                      : strings.wallet,
                  accountById[postings[index].accountId]?.name ??
                      postings[index].currency.code,
                  animateValue: true,
                ),
                if (index != 0)
                  DetailValue(
                    strings.receivedAmount,
                    amount(postings[index]),
                    monetary: true,
                    animateValue: true,
                  ),
                if (postings[index].currency != catalog.book.currency &&
                    postings[index].rate != null) ...[
                  DetailValue(
                    strings.bookValue,
                    visibleLedgerMoney(
                      context,
                      catalog.book.currency,
                      BigInt.from(
                        entryDisplayMinor(kind, postings[index].bookMinor),
                      ),
                      strings.localeName,
                    ),
                    animateValue: true,
                    monetary: true,
                  ),
                  DetailValue(
                    strings.exchangeRate,
                    '${postings[index].rate!.numerator}/${postings[index].rate!.denominator}',
                  ),
                ],
              ],
              if ((entry.memo ?? '').isNotEmpty)
                DetailValue(strings.note, entry.memo!, animateValue: true),
              if (entry.plan.allocations.length > 1)
                SectionHeading(strings.splitBreakdown),
              if (entry.plan.allocations.length > 1)
                for (final allocation in entry.plan.allocations)
                  DetailValue(
                    key: ValueKey(allocation.categoryId),
                    catalog.categories[allocation.categoryId]?.name ??
                        strings.category,
                    first == null
                        ? '—'
                        : visibleLedgerMoney(
                            context,
                            first.currency,
                            BigInt.from(allocation.minor).abs(),
                            strings.localeName,
                          ),
                    animateValue: true,
                    monetary: true,
                  ),
            ],
          ),
        ),
        EntryTagSection(entry),
        if (!moved && !deleted && (canEdit || refundAvailable != null)) ...[
          SectionHeading(strings.entryActions),
          LedgerActionGroup(
            children: [
              if (canEdit)
                LedgerOption(
                  title: strings.editEntry,
                  glyph: LedgerGlyphs.edit,
                  onPressed: _busy
                      ? null
                      : () => context.push('/edit/${entry.id}'),
                ),
              if (refundAvailable != null)
                LedgerOption(
                  title: strings.refund,
                  subtitle: refundAvailable.value == false
                      ? strings.fullyRefunded
                      : null,
                  glyph: LedgerGlyphs.transfer,
                  onPressed: _busy || refundAvailable.value != true
                      ? null
                      : () => context.push('/refund/${entry.id}'),
                ),
              if (kind == TransactionKind.expense)
                EntryReimbursement(entry, catalog),
            ],
          ),
        ],
        if (entry.plan.originalId case final String original)
          LedgerOption(
            title: strings.refundOriginal,
            glyph: LedgerGlyphs.book,
            onPressed: () => context.push('/details/$original'),
          ),
        if (!moved) EntryAttachments(entry),
        if (!deleted &&
            (kind == TransactionKind.expense ||
                kind == TransactionKind.income)) ...[
          SectionHeading(strings.entryTools),
          LedgerActionGroup(children: [EntryPresetActions(entry)]),
        ],
        if (!moved && !deleted) ...[
          const SizedBox(height: LedgerSpace.md),
          LedgerRule(),
          const SizedBox(height: LedgerSpace.xs),
          LedgerOption(
            title: strings.deleteEntry,
            glyph: LedgerGlyphs.delete,
            iconColor: colors.warm,
            compact: true,
            onPressed: _busy ? null : () => _change(entry, restore: false),
          ),
        ],
      ],
    );
  }
}
