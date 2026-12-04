import 'package:accounting/app/router/ledger_shared_surface.dart';
import 'package:accounting/features/ledger/presentation/entry_context_menu.dart';
import 'package:accounting/features/ledger/presentation/ledger_details_route.dart';
import 'package:accounting/core/money/money.dart';
import 'package:accounting/design_system/components.dart';
import 'package:accounting/design_system/ledger_dialog.dart';
import 'package:accounting/design_system/ledger_glyphs.dart';
import 'package:accounting/design_system/motion_section.dart';
import 'package:accounting/design_system/tokens.dart';
import 'package:accounting/features/ledger/application/extension_actions.dart';
import 'package:accounting/features/ledger/data/drift_ledger_repository.dart';
import 'package:accounting/features/ledger/domain/ledger.dart';
import 'package:accounting/features/ledger/domain/ledger_extensions.dart';
import 'package:accounting/features/ledger/presentation/ledger_date_picker.dart';
import 'package:accounting/features/ledger/presentation/ledger_format.dart';
import 'package:accounting/features/ledger/presentation/ledger_pages.dart';
import 'package:accounting/features/ledger/presentation/management_components.dart';
import 'package:accounting/l10n/generated/app_localizations.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

String reimbursementLabel(AppLocalizations strings, Reimbursement item) =>
    item.remainingMinor == 0
    ? item.paidMinor == 0
          ? strings.reimbursementClosedByRefund
          : strings.settledReimbursement
    : item.paidMinor == 0
    ? strings.pendingReimbursement
    : strings.partialReimbursement;

class EntryReimbursement extends ConsumerWidget {
  const EntryReimbursement(this.bill, this.catalog, {super.key});
  final LedgerTransaction bill;
  final LedgerCatalog catalog;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = reimbursementProvider(bill.id);
    final actions = ref.read(extensionActionsProvider);
    final result = ref.watch(provider);
    if (!result.hasValue && !result.hasError) return const SizedBox.shrink();
    return LedgerResult(
      value: result,
      retainOnRefresh: true,
      retry: () => ref.invalidate(provider),
      builder: (claim) => LedgerSection(child: _claim(context, actions, claim)),
    );
  }

  Widget? _claim(
    BuildContext context,
    ExtensionActions actions,
    Reimbursement? claim,
  ) {
    final strings = context.strings;
    if (claim == null) {
      if (bill.deletedAt != null) return null;
      return Align(
        alignment: AlignmentDirectional.centerStart,
        child: LedgerButton(
          label: strings.markReimbursement,
          glyph: LedgerGlyphs.wallet,
          onPressed: () => showManagementForm(
            context,
            strings.markReimbursement,
            (_, _) => [Text(strings.reimbursementHint)],
            () => actions.markReimbursement(bill),
          ),
        ),
      );
    }
    final currency = bill.plan.postings.first.currency;
    String money(int minor) => visibleLedgerMoney(
      context,
      currency,
      BigInt.from(minor),
      strings.localeName,
    );
    final label = reimbursementLabel(strings, claim);
    return prism.Surface(
      color: context.tones.surface,
      shape: RoundedRectangleBorder(borderRadius: LedgerSpace.control),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: LedgerSpace.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            LedgerMotionSwap(
              alignment: AlignmentDirectional.topStart,
              child: SectionHeading(label, key: ValueKey(label)),
            ),
            DetailValue(
              strings.reimbursementPaid,
              money(claim.paidMinor),
              animateValue: true,
              monetary: true,
            ),
            DetailValue(
              strings.reimbursementRemaining,
              money(claim.remainingMinor),
              animateValue: true,
              monetary: true,
            ),
            for (final receipt in claim.receipts)
              LedgerOption(
                key: ValueKey(receipt.id),
                title: strings.reimbursementReceipt,
                subtitle: ledgerDate(receipt.occurredAt),
                glyph: LedgerGlyphs.wallet,
                titleFlex: 3,
                adaptiveTrailing: Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: LedgerSharedElement(
                    LedgerSharedSlot.amount,
                    child: LedgerMotionAmount(
                      money(receipt.plan.postings.first.minor),
                      style: LedgerType.amount(context.tones.ink),
                      textAlign: TextAlign.end,
                      animate: false,
                    ),
                  ),
                ),
                onOpen: (origin) {
                  final posting = receipt.plan.postings.first;
                  openLedgerDetails(
                    context,
                    receipt.id,
                    origin,
                    preview: (
                      title: strings.reimbursementReceipt,
                      glyph: LedgerGlyphs.wallet,
                      tint: null,
                      amount: Money(posting.currency, posting.minor),
                      kind: receipt.plan.kind,
                    ),
                  );
                },
                onContextMenu: (anchor, press) =>
                    showEntryContextMenu(anchor, receipt.id, press),
              ),
            if (bill.deletedAt == null) ...[
              if (claim.remainingMinor > 0)
                LedgerOption(
                  title: strings.recordReimbursement,
                  glyph: LedgerGlyphs.income,
                  onPressed: () => _record(context, actions, claim, currency),
                ),
              if (claim.receipts.isEmpty)
                LedgerOption(
                  title: strings.unmarkReimbursement,
                  glyph: LedgerGlyphs.wallet,
                  onPressed: () => showManagementForm(
                    context,
                    strings.unmarkReimbursement,
                    (_, _) => [],
                    () => actions.removeReimbursement(bill.id),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _record(
    BuildContext context,
    ExtensionActions actions,
    Reimbursement claim,
    Currency currency,
  ) async {
    final strings = context.strings;
    final wallets = catalog.walletProfiles.values
        .where(
          (wallet) => !wallet.archived && wallet.account.currency == currency,
        )
        .map((wallet) => wallet.account)
        .toList();
    final attempt = const Uuid().v4();
    var amount = Money(currency, claim.remainingMinor).toDecimal();
    Account? target =
        wallets
            .where((item) => item.id == bill.plan.postings.first.accountId)
            .firstOrNull ??
        wallets.firstOrNull;
    final now = DateTime.now();
    var date = now.isBefore(bill.occurredAt) ? bill.occurredAt : now;
    await showManagementForm(
      context,
      strings.recordReimbursement,
      (dialog, redraw) => [
        Text(strings.reimbursementHint),
        LedgerTextField(
          label: strings.reimbursementPaid,
          initial: amount,
          sensitiveAmount: true,
          keyboard: const TextInputType.numberWithOptions(decimal: true),
          onChanged: (value) => amount = value,
        ),
        LedgerButton(
          label:
              '${strings.reimbursementAccount} · ${target?.name ?? currency.code}',
          animateLabel: true,
          onPressed: wallets.isEmpty
              ? null
              : () async {
                  final found = await selectLedgerOption(
                    dialog,
                    strings.reimbursementAccount,
                    wallets.map((item) => (item, item.name)),
                  );
                  if (dialog.mounted && found != null) {
                    redraw(() => target = found);
                  }
                },
        ),
        LedgerButton(
          label: ledgerDate(date),
          animateLabel: true,
          onPressed: () async {
            final chosen = await pickLedgerDateTime(dialog, date);
            if (dialog.mounted && chosen != null) redraw(() => date = chosen);
          },
        ),
      ],
      () async {
        final wallet = target;
        if (wallet == null) {
          throw const LedgerException(LedgerError.invalidRefund);
        }
        await actions.recordReimbursement(
          id: bill.id,
          attempt: attempt,
          account: wallet.id,
          minor: Money.parse(currency, amount.trim()).minor,
          date: date,
        );
      },
    );
  }
}
