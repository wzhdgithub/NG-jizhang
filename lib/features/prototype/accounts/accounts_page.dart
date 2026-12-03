import 'package:accounting/design_system/glass/ledger_dock.dart';
import 'package:accounting/design_system/components.dart';
import 'package:accounting/design_system/ledger_glyphs.dart';
import 'package:accounting/design_system/tokens.dart';
import 'package:accounting/features/prototype/sample_ledger.dart';
import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

class AccountsPage extends StatelessWidget {
  const AccountsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final colors = context.tones;
    return LedgerScroll(
      bottomSpace: LedgerDock.contentInset(context),
      collapsible: true,
      heading: PageHeading(title: strings.assets, eyebrow: strings.previewData),
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            color: colors.balance,
            borderRadius: LedgerSpace.panel,
          ),
          child: Padding(
            padding: const EdgeInsets.all(LedgerSpace.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  strings.netAssets,
                  style: LedgerType.body(colors.balanceMuted),
                ),
                const SizedBox(height: LedgerSpace.xs),
                Text(
                  SampleLedger.money(
                    strings,
                    SampleLedger.assetTotal - SampleLedger.debt,
                  ),
                  style: LedgerType.amount(
                    colors.balanceInk,
                    size: 40,
                    emphasized: true,
                  ),
                ),
                const SizedBox(height: LedgerSpace.lg),
                Wrap(
                  spacing: LedgerSpace.xl,
                  runSpacing: LedgerSpace.md,
                  children: [
                    _AssetMetric(strings.totalAssets, SampleLedger.assetTotal),
                    _AssetMetric(strings.totalLiability, SampleLedger.debt),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: LedgerSpace.sm),
        SectionHeading(strings.assetAccounts),
        for (final account in SampleAccount.values.where(
          (account) => account.balance >= 0,
        )) ...[_AccountRow(account), const LedgerRule()],
        const SizedBox(height: LedgerSpace.xs),
        SectionHeading(strings.creditAccounts),
        const _AccountRow(SampleAccount.creditCard),
      ],
    );
  }
}

class _AssetMetric extends StatelessWidget {
  const _AssetMetric(this.label, this.cents);
  final String label;
  final int cents;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: LedgerType.label(context.tones.balanceMuted)),
        const SizedBox(height: LedgerSpace.xxs),
        Text(
          SampleLedger.money(context.strings, cents),
          style: LedgerType.amount(context.tones.balanceInk, size: 18),
        ),
      ],
    );
  }
}

class _AccountRow extends StatelessWidget {
  const _AccountRow(this.account);
  final SampleAccount account;

  @override
  Widget build(BuildContext context) {
    final colors = context.tones;
    return LedgerOption(
      title: account.label(context.strings),
      glyph: LedgerGlyphs.wallet,
      trailing: Text(
        SampleLedger.money(context.strings, account.balance),
        style: LedgerType.amount(
          account.balance < 0 ? colors.warm : colors.ink,
          emphasized: true,
        ),
      ),
      onPressed: () => context.push('/accounts/${account.name}'),
    );
  }
}

class AccountDetailsPage extends StatelessWidget {
  const AccountDetailsPage({super.key, required this.account});
  final SampleAccount account;

  @override
  Widget build(BuildContext context) => LedgerScroll(
    heading: PageHeading(
      title: context.strings.accountDetails,
      eyebrow: context.strings.previewData,
      onBack: context.pop,
    ),
    children: [
      Text(
        account.label(context.strings),
        style: LedgerType.section(context.tones.ink),
      ),
      const SizedBox(height: LedgerSpace.md),
      DetailValue(
        context.strings.balance,
        SampleLedger.money(context.strings, account.balance),
      ),
    ],
  );
}
