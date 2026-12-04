import 'dart:async';

import 'package:accounting/app/router/ledger_shared_surface.dart';
import 'package:accounting/features/ledger/presentation/ledger_details_route.dart';
import 'package:accounting/design_system/components.dart';
import 'package:accounting/design_system/ledger_dialog.dart';
import 'package:accounting/design_system/ledger_glyphs.dart';
import 'package:accounting/design_system/motion_section.dart';
import 'package:accounting/design_system/tokens.dart';
import 'package:accounting/features/ledger/application/entry_editor.dart';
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
import 'package:prism_ui/icons/glyph.dart';
import 'package:prism_ui/icons/glyph_icon.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

class LiveEntryDetailsPage extends ConsumerStatefulWidget {
  const LiveEntryDetailsPage({super.key, required this.id, this.launch});
  final String id;
  final LedgerDetailsLaunch? launch;

  @override
  ConsumerState<LiveEntryDetailsPage> createState() => _LiveEntryDetailsState();
}

class _LiveEntryDetailsState extends ConsumerState<LiveEntryDetailsPage> {
  bool _busy = false;
  bool _entered = false;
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
    final route = ModalRoute.of(context);
    final launch = widget.launch;
    if (launch != null) launch.completed = route?.completed;
    final animation = route?.animation;
    final data = result.value;
    final realHeader = data == null
        ? null
        : _entryHeader(data.entry, data.catalog, moved: moved);
    return LedgerScroll(
      sharedSurface: true,
      heading: PageHeading(
        title: strings.details,
        onBack: () => ledgerBack(context),
      ),
      children: [
        AnimatedBuilder(
          animation: animation ?? kAlwaysCompleteAnimation,
          builder: (context, child) {
            if (animation?.isCompleted != false) _entered = true;
            final preview = launch?.preview;
            // Keep the destination laid out from the first paint, including
            // when the ledger and its catalog are still being read.
            final header =
                preview != null &&
                    (!_entered || result.isLoading && realHeader == null)
                ? _EntryHeader(
                    title: preview.title,
                    glyph: preview.glyph,
                    tint: preview.tint ?? context.tones.highlightInk,
                    amount: preview.amount == null
                        ? null
                        : visibleLedgerMoney(
                            context,
                            preview.amount!.currency,
                            BigInt.from(
                              entryDisplayMinor(
                                preview.kind,
                                preview.amount!.minor,
                              ),
                            ),
                            strings.localeName,
                          ),
                    shared: true,
                    account: realHeader?.account,
                    date: realHeader?.date,
                    extra: realHeader?.extra,
                  )
                : realHeader;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [?header, child!],
            );
          },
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

  _EntryHeader _entryHeader(
    LedgerTransaction entry,
    LedgerCatalog catalog, {
    required bool moved,
  }) {
    final strings = context.strings;
    final colors = context.tones;
    final kind = entry.plan.kind;
    final first = entry.plan.postings
        .where((posting) => posting.bucket == PostingBucket.account)
        .firstOrNull;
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
    return _EntryHeader(
      title: categoryLabel,
      glyph: glyph,
      tint: tint,
      amount: first == null
          ? null
          : visibleLedgerMoney(
              context,
              first.currency,
              BigInt.from(entryDisplayMinor(kind, first.minor)),
              strings.localeName,
            ),
      account: kind == TransactionKind.transfer || first == null
          ? null
          : catalog.accounts
                    .where((account) => account.id == first.accountId)
                    .firstOrNull
                    ?.name ??
                first.currency.code,
      date: entry.occurredAt,
      extra: category != null && kind == TransactionKind.refund
          ? kindLabel
          : null,
      shared: entry.deletedAt == null && !moved,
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
    final canEdit = entry.canEditEntry;
    String amount(Posting posting) => visibleLedgerMoney(
      context,
      posting.currency,
      BigInt.from(entryDisplayMinor(kind, posting.minor)),
      strings.localeName,
    );

    final canRefund = refundAvailable != null;
    final showTools =
        !deleted &&
        (kind == TransactionKind.expense || kind == TransactionKind.income);
    final hasExchange = postings.any(
      (posting) =>
          posting.currency != catalog.book.currency && posting.rate != null,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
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

class _EntryHeader extends StatelessWidget {
  const _EntryHeader({
    required this.title,
    required this.glyph,
    required this.tint,
    required this.amount,
    required this.shared,
    this.account,
    this.date,
    this.extra,
  });

  final String title;
  final Glyph glyph;
  final Color tint;
  final String? amount;
  final bool shared;
  final String? account;
  final DateTime? date;
  final String? extra;

  @override
  Widget build(BuildContext context) {
    final colors = context.tones;
    final badge = LedgerBadgeStyle(
      glyph,
      tint,
      tint.withValues(alpha: .12),
      26,
    );
    Widget anchor(LedgerSharedSlot slot, Widget child) => shared
        ? LedgerSharedElement(slot, destination: true, child: child)
        : child;

    return Padding(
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
            destination: shared,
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
                title,
                textAlign: TextAlign.center,
                style: LedgerType.item(colors.ink),
              ),
            ),
          ),
          if (amount case final value?) ...[
            const SizedBox(height: LedgerSpace.xxs),
            anchor(
              LedgerSharedSlot.amount,
              LedgerMotionAmount(
                value,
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
              if (extra case final label?)
                Text(label, style: LedgerType.label(colors.muted)),
              if (account case final label?)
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
                      child: Text(label, style: LedgerType.label(colors.muted)),
                    ),
                  ],
                ),
              if (date case final time?)
                Text(
                  ledgerDate(time),
                  style: LedgerType.label(colors.muted),
                  textAlign: TextAlign.center,
                ),
            ],
          ),
        ],
      ),
    );
  }
}
