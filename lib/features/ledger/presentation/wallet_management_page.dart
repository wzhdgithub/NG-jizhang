import 'package:accounting/design_system/components.dart';
import 'package:accounting/design_system/elastic_card.dart';
import 'package:accounting/design_system/glass/ledger_dock.dart';
import 'package:accounting/design_system/ledger_dialog.dart';
import 'package:accounting/design_system/ledger_glyphs.dart';
import 'package:accounting/design_system/tokens.dart';
import 'package:accounting/core/money/money.dart';
import 'package:accounting/features/ledger/application/ledger_view_models.dart';
import 'package:accounting/features/ledger/application/management_view_models.dart';
import 'package:accounting/features/ledger/domain/ledger.dart';
import 'package:accounting/features/ledger/domain/ledger_management.dart';
import 'package:accounting/features/ledger/presentation/ledger_format.dart';
import 'package:accounting/features/ledger/presentation/ledger_pages.dart';
import 'package:accounting/features/ledger/presentation/management_components.dart';
import 'package:accounting/features/ledger/presentation/wallet_form.dart';
import 'package:accounting/features/security/presentation/privacy_scope.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:prism_ui/icons/glyph.dart';

class LedgerPortfolioPage extends ConsumerWidget {
  const LedgerPortfolioPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.strings;
    final hidden = AmountPrivacy.hides(context);
    final request = ledgerCatalogProvider(strings.localeName);
    final catalog = ref.watch(request);
    final book = catalog.value?.book;
    final portfolioRequest = book == null ? null : portfolioProvider(book.id);
    final values = portfolioRequest == null
        ? null
        : ref.watch(portfolioRequest);
    return LedgerScroll(
      bottomSpace: LedgerDock.contentInset(context),
      children: [
        PageHeading(
          title: strings.assets,
          eyebrow: book?.name,
          action: book == null
              ? null
              : LedgerIconButton(
                  glyph: LedgerGlyphs.add,
                  label: strings.newWallet,
                  onPressed: () => showWalletForm(context, ref, book),
                ),
        ),
        LedgerResult(
          value: catalog,
          retry: () => ref.invalidate(request),
          builder: (catalog) {
            return LedgerResult(
              key: ValueKey(catalog.book.id),
              value: values!,
              retainOnRefresh: true,
              retry: () => ref.invalidate(portfolioRequest!),
              builder: (portfolio) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (portfolio.valued case final total?)
                    _Position(total)
                  else ...[
                    LedgerFormError(strings.missingValuation),
                    SectionHeading(strings.portfolioByCurrency),
                    for (final total in portfolio.native) _Position(total),
                  ],
                  const SizedBox(height: LedgerSpace.sm),
                  if (portfolio.balances.isEmpty) Text(strings.noAccounts),
                  for (final side in AccountKind.values)
                    if (portfolio.balances.any(
                      (item) => item.wallet.account.kind == side,
                    )) ...[
                      SectionHeading(
                        side == AccountKind.asset
                            ? strings.assetAccounts
                            : strings.liabilityAccounts,
                      ),
                      LedgerPanel(
                        inset: const EdgeInsets.symmetric(
                          horizontal: LedgerSpace.sm,
                        ),
                        child: Column(
                          children: [
                            for (final balance in portfolio.balances.where(
                              (item) => item.wallet.account.kind == side,
                            )) ...[
                              ElasticCard(
                                key: ValueKey(balance.wallet.account.id),
                                strength: LedgerMotion.rowCardStrength,
                                child: LedgerOption(
                                  showPressEffect: !LedgerMotion.enabled(
                                    context,
                                  ),
                                  title: balance.wallet.account.name,
                                  subtitle: _walletSubtitle(context, balance),
                                  glyph: _walletGlyph(balance.wallet.type),
                                  iconColor: _walletTone(
                                    context,
                                    balance.wallet.type,
                                  ),
                                  chevronWithTrailing: true,
                                  trailing: Flexible(
                                    child: Align(
                                      alignment: AlignmentDirectional.centerEnd,
                                      child: LedgerMotionAmount(
                                        visibleLedgerMoney(
                                          context,
                                          balance.wallet.account.currency,
                                          balance.economicMinor,
                                          strings.localeName,
                                        ),
                                        style: LedgerType.amount(
                                          !hidden &&
                                                  balance
                                                      .economicMinor
                                                      .isNegative
                                              ? context.tones.warm
                                              : context.tones.ink,
                                        ),
                                        animate: !AmountPrivacy.hides(context),
                                        textAlign: TextAlign.end,
                                      ),
                                    ),
                                  ),
                                  onPressed: () => context.push(
                                    '/wallet/${balance.wallet.account.id}',
                                  ),
                                ),
                              ),
                              const LedgerRule(),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(height: LedgerSpace.xs),
                    ],
                ],
              ),
            );
          },
        ),
      ],
    );
  }
}

Glyph _walletGlyph(WalletType type) => switch (type) {
  WalletType.cash => LedgerGlyphs.cash,
  WalletType.bank => LedgerGlyphs.wallet,
  WalletType.creditCard => LedgerGlyphs.creditCard,
  WalletType.wechat => LedgerGlyphs.chat,
  WalletType.alipay => LedgerGlyphs.phone,
  WalletType.credit => LedgerGlyphs.calendar,
  WalletType.investment => LedgerGlyphs.chart,
  WalletType.borrowed || WalletType.lent => LedgerGlyphs.transfer,
  WalletType.virtual => LedgerGlyphs.tag,
  WalletType.custom => LedgerGlyphs.archive,
  WalletType.customLiability => LedgerGlyphs.book,
};

Color _walletTone(BuildContext context, WalletType type) => switch (type) {
  WalletType.bank || WalletType.alipay => ledgerTint(context, LedgerTint.blue),
  WalletType.creditCard ||
  WalletType.credit => ledgerTint(context, LedgerTint.purple),
  WalletType.borrowed || WalletType.customLiability => context.tones.warm,
  _ => context.tones.positive,
};

String? _walletSubtitle(BuildContext context, WalletBalance balance) {
  final strings = context.strings;
  final wallet = balance.wallet;
  final type = walletLabel(strings, wallet.type);
  final side = wallet.account.kind;
  final parts = [
    if (type != wallet.account.name) type,
    if (wallet.archived) strings.archivedItem,
    if (!AmountPrivacy.hides(context) && balance.minor.isNegative)
      side == AccountKind.asset
          ? strings.walletOverdraft
          : strings.walletCreditBalance,
  ];
  return parts.isEmpty ? null : parts.join(' · ');
}

class _Position extends StatelessWidget {
  const _Position(this.value);
  final AssetPosition value;

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    String display(BigInt amount) =>
        visibleLedgerMoney(context, value.currency, amount, strings.localeName);
    return LedgerBalancePanel(
      label: strings.netAssets,
      caption: value.currency.code,
      value: display(value.assets - value.liabilities),
      breakdown: [
        (strings.totalAssets, display(value.assets)),
        (strings.totalLiability, display(value.liabilities)),
      ],
    );
  }
}

class WalletDetailsPage extends ConsumerWidget {
  const WalletDetailsPage({super.key, required this.id});
  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.strings;
    final request = ledgerCatalogProvider(strings.localeName);
    final catalog = ref.watch(request);
    final book = catalog.value?.book;
    final portfolioRequest = book == null ? null : portfolioProvider(book.id);
    final values = portfolioRequest == null
        ? null
        : ref.watch(portfolioRequest);
    return LedgerScroll(
      heading: PageHeading(
        title: strings.accountDetails,
        compact: true,
        onBack: () => ledgerBack(context),
      ),
      children: [
        LedgerResult(
          value: ref.watch(request),
          retry: () => ref.invalidate(request),
          builder: (catalog) {
            return LedgerResult(
              key: ValueKey(catalog.book.id),
              value: values!,
              retainOnRefresh: true,
              retry: () => ref.invalidate(portfolioRequest!),
              builder: (portfolio) {
                final balance = portfolio.balances
                    .where((item) => item.wallet.account.id == id)
                    .firstOrNull;
                if (balance == null) return Text(strings.noAccounts);
                return _WalletBody(
                  book: catalog.book,
                  balance: balance,
                  ref: ref,
                );
              },
            );
          },
        ),
      ],
    );
  }
}

class _WalletBody extends StatelessWidget {
  const _WalletBody({
    required this.book,
    required this.balance,
    required this.ref,
  });
  final Book book;
  final WalletBalance balance;
  final WidgetRef ref;

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final wallet = balance.wallet;
    final account = wallet.account;
    final id = account.id;
    void transfer({bool receiving = false}) {
      context.push(
        Uri(
          path: '/entry',
          queryParameters: {receiving ? 'to' : 'from': id},
        ).toString(),
      );
    }

    final actions = <(String, VoidCallback)>[
      (
        strings.editWallet,
        () => showWalletForm(context, ref, book, existing: wallet),
      ),
      (
        strings.flow,
        () => context.push(
          Uri(path: '/activity', queryParameters: {'account': id}).toString(),
        ),
      ),
      if (!wallet.archived) ...[
        (strings.adjustment, () => _calibrate(context)),
        if (wallet.type.revolving)
          (strings.payCredit, () => transfer(receiving: true))
        else if (wallet.type == WalletType.borrowed) ...[
          (strings.borrowFunds, () => transfer()),
          (strings.repayPrincipal, () => transfer(receiving: true)),
        ] else if (wallet.type == WalletType.lent) ...[
          (strings.lendFunds, () => transfer(receiving: true)),
          (strings.receivePrincipal, () => transfer()),
        ] else
          (strings.transfer, () => transfer()),
      ],
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ElasticCard(
          strength: LedgerMotion.compactCardStrength,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SectionHeading(
                account.name,
                trailing: wallet.archived
                    ? strings.archivedItem
                    : walletLabel(strings, wallet.type),
              ),
              DetailValue(
                strings.balance,
                visibleLedgerMoney(
                  context,
                  account.currency,
                  balance.minor,
                  strings.localeName,
                ),
                animateValue: true,
                monetary: true,
              ),
              if (wallet.limitMinor case final limit?) ...[
                DetailValue(
                  strings.creditLimit,
                  visibleLedgerMoney(
                    context,
                    account.currency,
                    BigInt.from(limit),
                    strings.localeName,
                  ),
                  animateValue: true,
                  monetary: true,
                ),
                DetailValue(
                  strings.availableCredit,
                  visibleLedgerMoney(
                    context,
                    account.currency,
                    BigInt.from(limit) - balance.minor,
                    strings.localeName,
                  ),
                  animateValue: true,
                  monetary: true,
                ),
              ],
              if (wallet.statementDay case final day?)
                DetailValue(strings.statementDay, day.toString()),
              if (wallet.paymentDay case final day?) ...[
                DetailValue(strings.paymentDay, day.toString()),
                DetailValue(
                  strings.nextPayment,
                  ledgerDay(nextMonthlyPayment(DateTime.now(), day)),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: LedgerSpace.md),
        Wrap(
          spacing: LedgerSpace.xs,
          runSpacing: LedgerSpace.xs,
          children: [
            for (final (label, pressed) in actions)
              LedgerButton(label: label, onPressed: pressed),
          ],
        ),
      ],
    );
  }

  Future<void> _calibrate(BuildContext context) async {
    final strings = context.strings;
    final currency = balance.wallet.account.currency;
    final actions = ref.read(managementActionsProvider);
    var amount = '';
    var note = '';
    await showManagementForm(
      context,
      strings.adjustment,
      (dialog, _) => [
        LedgerTextField(
          label: '${strings.targetBalance} · ${currency.code}',
          initial: amount,
          onChanged: (value) => amount = value,
          sensitiveAmount: true,
          keyboard: const TextInputType.numberWithOptions(
            decimal: true,
            signed: true,
          ),
        ),
        LedgerTextField(
          label: strings.note,
          initial: note,
          onChanged: (value) => note = value,
          multiline: true,
        ),
      ],
      () => actions.calibrate(
        balance.wallet.account.id,
        Money.parse(currency, amount.trim()),
        note.trim().isEmpty ? null : note.trim(),
      ),
    );
  }
}
