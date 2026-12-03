import 'dart:async';

import 'package:accounting/app/router/ledger_shared_surface.dart';
import 'package:accounting/features/ledger/presentation/ledger_details_route.dart';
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
import 'package:prism_ui/prism_ui.dart' as prism;

class LiveEntryDetailsPage extends ConsumerStatefulWidget {
  const LiveEntryDetailsPage({super.key, required this.id});
  final String id;

  @override
  ConsumerState<LiveEntryDetailsPage> createState() => _LiveEntryDetailsState();
}

class _LiveEntryDetailsState extends ConsumerState<LiveEntryDetailsPage> {
  bool _busy = false;
  String? _undoVersion;
  Timer? _undoTimer;

  @override
  void dispose() {
    _undoTimer?.cancel();
    super.dispose();
  }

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
      final updated = restore
          ? await actions.restore(entry)
          : await actions.remove(entry);
      _undoTimer?.cancel();
      if (!mounted) return;
      LedgerMotion.haptic(context, confirm: true);
      setState(() {
        _undoVersion = restore ? null : updated.version;
        _message = restore ? strings.entryRestored : strings.entryDeleted;
      });
      if (!restore) {
        _undoTimer = Timer(const Duration(seconds: 10), () {
          if (mounted) setState(() => _undoVersion = null);
        });
      }
    } catch (error) {
      if (mounted) setState(() => _message = managementProblem(strings, error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final provider = ledgerDetailDataProvider(widget.id);
    final result = ref.watch(provider);
    final moved = ref.watch(entryMovedProvider(widget.id)).value ?? false;
    final entry = result.value?.entry;
    final refund =
        !moved &&
            entry != null &&
            entry.deletedAt == null &&
            entry.plan.kind == TransactionKind.expense
        ? ref.watch(entryRefundCapacityProvider(entry.id))
        : null;
    final animation = ModalRoute.of(context)?.animation;
    return LedgerScroll(
      sharedSurface: true,
      heading: PageHeading(
        title: strings.details,
        onBack: () => ledgerBack(context),
        compact: true,
      ),
      children: [
        AnimatedBuilder(
          animation: animation ?? kAlwaysCompleteAnimation,
          builder: (context, child) =>
              !result.hasValue && animation?.isCompleted == false
              ? const SizedBox.shrink()
              : child!,
          child: LedgerResult(
            value: result,
            retainOnRefresh: true,
            retry: () {
              final details = ledgerDetailsProvider(widget.id);
              final bookId = ref.read(details).value?.bookId;
              ref.invalidate(details);
              if (bookId != null) {
                ref.invalidate(catalogForBookProvider(bookId));
              }
              ref.invalidate(provider);
            },
            builder: (data) {
              if (data == null) return Text(strings.entryMissing);
              return _content(
                data.entry,
                data.catalog,
                moved: moved,
                refundAvailable: refund,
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
    final badge = LedgerBadgeStyle(
      glyph,
      tint,
      tint.withValues(alpha: .12),
      26,
    );
    final canRefund = refundAvailable != null;
    final showTools =
        !deleted &&
        (kind == TransactionKind.expense || kind == TransactionKind.income);
    final account = first == null
        ? null
        : accountById[first.accountId]?.name ?? first.currency.code;
    final hasExchange = postings.any(
      (posting) =>
          posting.currency != catalog.book.currency && posting.rate != null,
    );

    Widget anchor(LedgerSharedSlot slot, Widget child) => deleted || moved
        ? child
        : LedgerSharedElement(slot, destination: true, child: child);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            LedgerSpace.sm,
            LedgerSpace.sm,
            LedgerSpace.sm,
            LedgerSpace.md,
          ),
          child: Column(
            children: [
              LedgerSharedElement(
                LedgerSharedSlot.badge,
                destination: !deleted && !moved,
                badge: badge,
                radius: 16,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: badge.fill,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: SizedBox.square(
                    dimension: 52,
                    child: Center(
                      child: GlyphIcon(glyph, size: badge.size, color: tint),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: LedgerSpace.xs),
              Semantics(
                header: true,
                child: anchor(
                  LedgerSharedSlot.category,
                  Text(
                    categoryLabel,
                    textAlign: TextAlign.center,
                    style: LedgerType.item(colors.ink),
                  ),
                ),
              ),
              if (first != null) ...[
                const SizedBox(height: LedgerSpace.xxs),
                anchor(
                  LedgerSharedSlot.amount,
                  LedgerMotionAmount(
                    amount(first),
                    style: LedgerType.amount(
                      colors.ink,
                      size: 38,
                      emphasized: true,
                    ),
                    animate: !AmountPrivacy.hides(context),
                    textAlign: TextAlign.center,
                  ),
                ),
              ],
              const SizedBox(height: LedgerSpace.xs),
              Wrap(
                spacing: LedgerSpace.xs,
                runSpacing: LedgerSpace.xxs,
                alignment: WrapAlignment.center,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (category != null && kind == TransactionKind.refund)
                    Text(kindLabel, style: LedgerType.label(colors.muted)),
                  if (account != null && kind != TransactionKind.transfer)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        GlyphIcon(
                          LedgerGlyphs.wallet,
                          color: colors.muted,
                          size: 14,
                        ),
                        const SizedBox(width: LedgerSpace.xxs),
                        Flexible(
                          child: Text(
                            account,
                            style: LedgerType.label(colors.muted),
                          ),
                        ),
                      ],
                    ),
                  Text(
                    ledgerDate(entry.occurredAt),
                    style: LedgerType.label(colors.muted),
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ],
          ),
        ),
        if (!moved && !deleted && (canEdit || canRefund)) ...[
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (canEdit)
                  Expanded(
                    child: LedgerButton(
                      label: strings.editEntry,
                      glyph: LedgerGlyphs.edit,
                      primary: true,
                      onPressed: _busy
                          ? null
                          : () => context.push('/edit/${entry.id}'),
                    ),
                  ),
                if (canEdit && canRefund) const SizedBox(width: LedgerSpace.xs),
                if (canRefund)
                  Expanded(
                    child: LedgerButton(
                      label: strings.refund,
                      glyph: LedgerGlyphs.transfer,
                      onPressed: _busy || refundAvailable.value != true
                          ? null
                          : () => context.push('/refund/${entry.id}'),
                    ),
                  ),
              ],
            ),
          ),
          if (refundAvailable?.value == false)
            Padding(
              padding: const EdgeInsets.only(top: LedgerSpace.xs),
              child: Text(
                strings.fullyRefunded,
                textAlign: TextAlign.end,
                style: LedgerType.label(colors.muted),
              ),
            ),
          const SizedBox(height: LedgerSpace.md),
        ],
        LedgerMotionSwap(
          alignment: AlignmentDirectional.topStart,
          child: _message == null
              ? const SizedBox.shrink()
              : Padding(
                  key: ValueKey(_message),
                  padding: const EdgeInsets.only(bottom: LedgerSpace.xs),
                  child: Semantics(
                    liveRegion: true,
                    child: Text(
                      _message!,
                      style: LedgerType.body(colors.accent),
                    ),
                  ),
                ),
        ),
        if (moved)
          LedgerStatus(strings.movedBill, style: LedgerType.body(colors.muted))
        else if (deleted && _undoVersion == entry.version)
          LedgerButton(
            label: strings.undoDeletion,
            animateLabel: true,
            primary: true,
            onPressed: _busy ? null : () => _change(entry, restore: true),
          ),
        if (kind == TransactionKind.transfer || hasExchange)
          for (final (index, posting) in postings.indexed) ...[
            if (kind == TransactionKind.transfer)
              DetailValue(
                index == 0 ? strings.fromAccount : strings.toAccount,
                accountById[posting.accountId]?.name ?? posting.currency.code,
              ),
            if (index != 0)
              DetailValue(
                strings.receivedAmount,
                amount(posting),
                monetary: true,
              ),
            if (posting.currency != catalog.book.currency &&
                posting.rate != null) ...[
              DetailValue(
                strings.bookValue,
                visibleLedgerMoney(
                  context,
                  catalog.book.currency,
                  BigInt.from(entryDisplayMinor(kind, posting.bookMinor)),
                  strings.localeName,
                ),
                monetary: true,
              ),
              DetailValue(
                strings.exchangeRate,
                '${posting.rate!.numerator}/${posting.rate!.denominator}',
              ),
            ],
          ],
        if ((entry.memo ?? '').isNotEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: LedgerSpace.sm),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(strings.note, style: LedgerType.label(colors.muted)),
                const SizedBox(height: LedgerSpace.xxs),
                Text(entry.memo!, style: LedgerType.body(colors.ink)),
              ],
            ),
          ),
        if (entry.plan.allocations.length > 1) ...[
          SectionHeading(strings.splitBreakdown),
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
              monetary: true,
            ),
        ],
        if (entry.plan.originalId case final String original)
          LedgerOption(
            title: strings.refundOriginal,
            glyph: LedgerGlyphs.book,
            onPressed: () => context.push('/details/$original'),
          ),
        if (!moved && !deleted && kind == TransactionKind.expense)
          EntryReimbursement(entry, catalog),
        EntryTagSection(entry),
        if (!moved) EntryAttachments(entry),
        if (showTools) _EntryTools(entry, busy: _busy),
        if (!moved && !deleted) ...[
          const SizedBox(height: LedgerSpace.md),
          const LedgerRule(),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: prism.PressSurface(
              fill: const Color(0x00000000),
              shape: RoundedRectangleBorder(borderRadius: LedgerSpace.control),
              minimum: const BoxConstraints(
                minHeight: LedgerSpace.controlHeight,
              ),
              padding: const EdgeInsets.symmetric(horizontal: LedgerSpace.xs),
              onPressed: _busy ? null : () => _change(entry, restore: false),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  GlyphIcon(LedgerGlyphs.delete, size: 18, color: colors.warm),
                  const SizedBox(width: LedgerSpace.xs),
                  Flexible(
                    child: Text(
                      strings.deleteEntry,
                      style: LedgerType.body(colors.warm),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _EntryTools extends StatefulWidget {
  const _EntryTools(this.entry, {required this.busy});

  final LedgerTransaction entry;
  final bool busy;

  @override
  State<_EntryTools> createState() => _EntryToolsState();
}

class _EntryToolsState extends State<_EntryTools> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: LedgerSpace.sm),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LedgerOption(
          title: context.strings.entryTools,
          glyph: LedgerGlyphs.book,
          compact: true,
          expanded: _expanded,
          onPressed: widget.busy
              ? null
              : () => setState(() => _expanded = !_expanded),
        ),
        LedgerSection(
          child: _expanded ? EntryPresetActions(widget.entry) : null,
        ),
      ],
    ),
  );
}
