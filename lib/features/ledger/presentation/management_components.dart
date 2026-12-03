import 'package:accounting/core/money/money.dart';
import 'package:accounting/design_system/components.dart';
import 'package:accounting/design_system/ledger_dialog.dart';
import 'package:accounting/design_system/ledger_glyphs.dart';
import 'package:accounting/design_system/motion_section.dart';
import 'package:accounting/design_system/tokens.dart';
import 'package:accounting/features/ledger/domain/ledger.dart';
import 'package:accounting/features/ledger/domain/ledger_management.dart';
import 'package:accounting/features/ledger/presentation/ledger_format.dart';
import 'package:accounting/l10n/generated/app_localizations.dart';
import 'package:accounting/features/security/application/privacy_controller.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/glyph.dart';

const bookDecoration = (symbol: LedgerSymbol.book, tint: LedgerTint.green);
const expenseDecoration = (
  symbol: LedgerSymbol.shopping,
  tint: LedgerTint.green,
);
const incomeDecoration = (symbol: LedgerSymbol.income, tint: LedgerTint.green);

String purposeLabel(AppLocalizations strings, BookPurpose purpose) =>
    switch (purpose) {
      BookPurpose.personal => strings.personalBook,
      BookPurpose.family => strings.familyBook,
      BookPurpose.travel => strings.travelBook,
      BookPurpose.custom => strings.customBook,
    };

String walletLabel(AppLocalizations strings, WalletType type) => switch (type) {
  WalletType.cash => strings.cash,
  WalletType.bank => strings.bank,
  WalletType.wechat => strings.wechat,
  WalletType.alipay => strings.alipay,
  WalletType.creditCard => strings.creditCard,
  WalletType.credit => strings.creditWallet,
  WalletType.investment => strings.investmentWallet,
  WalletType.virtual => strings.virtualWallet,
  WalletType.borrowed => strings.borrowedWallet,
  WalletType.lent => strings.lentWallet,
  WalletType.custom => strings.customAsset,
  WalletType.customLiability => strings.customLiability,
};

String symbolLabel(AppLocalizations strings, LedgerSymbol symbol) =>
    switch (symbol) {
      LedgerSymbol.book => strings.symbolBook,
      LedgerSymbol.wallet => strings.symbolWallet,
      LedgerSymbol.food => strings.symbolFood,
      LedgerSymbol.transport => strings.symbolTransport,
      LedgerSymbol.shopping => strings.symbolShopping,
      LedgerSymbol.income => strings.symbolIncome,
      LedgerSymbol.chart => strings.symbolChart,
      LedgerSymbol.person => strings.symbolPerson,
      LedgerSymbol.home => strings.symbolHome,
      LedgerSymbol.phone => strings.symbolPhone,
      LedgerSymbol.health => strings.symbolHealth,
      LedgerSymbol.leisure => strings.symbolLeisure,
      LedgerSymbol.gift => strings.symbolGift,
      LedgerSymbol.travel => strings.symbolTravel,
    };

Glyph ledgerSymbol(LedgerSymbol symbol) => switch (symbol) {
  LedgerSymbol.book => LedgerGlyphs.book,
  LedgerSymbol.wallet => LedgerGlyphs.wallet,
  LedgerSymbol.food => LedgerGlyphs.coffee,
  LedgerSymbol.transport => LedgerGlyphs.transit,
  LedgerSymbol.shopping => LedgerGlyphs.bag,
  LedgerSymbol.income => LedgerGlyphs.income,
  LedgerSymbol.chart => LedgerGlyphs.chart,
  LedgerSymbol.person => LedgerGlyphs.person,
  LedgerSymbol.home => LedgerGlyphs.home,
  LedgerSymbol.phone => LedgerGlyphs.phone,
  LedgerSymbol.health => LedgerGlyphs.health,
  LedgerSymbol.leisure => LedgerGlyphs.leisure,
  LedgerSymbol.gift => LedgerGlyphs.gift,
  LedgerSymbol.travel => LedgerGlyphs.travel,
};

String tintLabel(AppLocalizations strings, LedgerTint tint) => switch (tint) {
  LedgerTint.green => strings.greenTint,
  LedgerTint.blue => strings.blueTint,
  LedgerTint.clay => strings.clayTint,
  LedgerTint.purple => strings.purpleTint,
  LedgerTint.gray => strings.grayTint,
};

Color ledgerTint(BuildContext context, LedgerTint tint) {
  final dark = context.tones.dark;
  return switch (tint) {
    LedgerTint.green => context.tones.highlightInk,
    LedgerTint.blue => dark ? const Color(0xFFA8CAEE) : const Color(0xFF305B82),
    LedgerTint.clay => dark ? const Color(0xFFF6AF98) : const Color(0xFF8B4532),
    LedgerTint.purple =>
      dark ? const Color(0xFFDDBCF9) : const Color(0xFF6F498B),
    LedgerTint.gray => context.tones.muted,
  };
}

Future<Currency?> pickCurrency(BuildContext context, Currency current) async {
  final strings = context.strings;
  final standard = <String, int>{
    'CNY': 2,
    'USD': 2,
    'HKD': 2,
    'EUR': 2,
    'JPY': 0,
    'KRW': 0,
    'GBP': 2,
    'CAD': 2,
    'AUD': 2,
    'SGD': 2,
    'TWD': 2,
  };
  final result = await selectLedgerOption<String>(
    context,
    strings.walletCurrency,
    [
      for (final key in standard.keys) (key, key),
      ('custom', strings.customCurrency),
    ],
  );
  if (result == null || !context.mounted) return null;
  if (result != 'custom') return Currency(result, standard[result]!);
  var code = current.code;
  var scale = current.scale.toString();
  Currency? value;
  await showManagementForm(
    context,
    strings.customCurrency,
    (dialog, _) => [
      LedgerTextField(
        label: strings.currencyCode,
        initial: code,
        onChanged: (next) => code = next,
      ),
      LedgerTextField(
        label: strings.fractionDigits,
        initial: scale,
        onChanged: (next) => scale = next,
        keyboard: TextInputType.number,
      ),
    ],
    () async {
      value = Currency(code.trim().toUpperCase(), int.parse(scale.trim()));
    },
  );
  return value;
}

class DecorationFields extends StatelessWidget {
  const DecorationFields({
    super.key,
    required this.value,
    required this.onChanged,
  });
  final LedgerDecoration value;
  final ValueChanged<LedgerDecoration> onChanged;

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    return Wrap(
      spacing: LedgerSpace.xs,
      runSpacing: LedgerSpace.xs,
      children: [
        LedgerButton(
          label:
              '${strings.symbolLabel} · ${symbolLabel(strings, value.symbol)}',
          glyph: ledgerSymbol(value.symbol),
          onPressed: () async {
            final chosen = await selectLedgerOption(
              context,
              strings.symbolLabel,
              LedgerSymbol.values.map(
                (symbol) => (symbol, symbolLabel(strings, symbol)),
              ),
            );
            if (context.mounted && chosen != null) {
              onChanged((symbol: chosen, tint: value.tint));
            }
          },
        ),
        LedgerButton(
          label: '${strings.tintLabel} · ${tintLabel(strings, value.tint)}',
          onPressed: () async {
            final chosen = await selectLedgerOption(
              context,
              strings.tintLabel,
              LedgerTint.values.map((tint) => (tint, tintLabel(strings, tint))),
            );
            if (context.mounted && chosen != null) {
              onChanged((symbol: value.symbol, tint: chosen));
            }
          },
        ),
      ],
    );
  }
}

Future<bool> showManagementForm(
  BuildContext context,
  String title,
  List<Widget> Function(BuildContext, StateSetter) fields,
  Future<void> Function() save, {
  String? submitLabel,
  bool danger = false,
}) async {
  var busy = false;
  Object? error;
  final done = await showLedgerDialog<bool>(
    context,
    title: title,
    scrollBody: false,
    body: (dialog) => StatefulBuilder(
      builder: (context, redraw) => PopScope<bool>(
        canPop: !busy,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Flexible(
              child: ExcludeFocus(
                excluding: busy,
                child: IgnorePointer(
                  ignoring: busy,
                  child: SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final field in fields(context, redraw))
                          Padding(
                            key: field.key == null ? null : ValueKey(field.key),
                            padding: const EdgeInsets.only(
                              bottom: LedgerSpace.sm,
                            ),
                            child: field,
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            LedgerStatus(
              error == null ? null : managementProblem(context.strings, error!),
              style: LedgerType.label(context.tones.warm),
            ),
            LedgerButton(
              label: busy
                  ? context.strings.sendingEntry
                  : submitLabel ?? context.strings.apply,
              animateLabel: true,
              primary: true,
              danger: danger,
              onPressed: busy
                  ? null
                  : () async {
                      if (busy) return;
                      FocusScope.of(context).unfocus();
                      redraw(() {
                        busy = true;
                        error = null;
                      });
                      try {
                        await save();
                        if (dialog.mounted &&
                            ModalRoute.of(dialog)?.isCurrent == true) {
                          LedgerMotion.haptic(dialog, confirm: true);
                          Navigator.of(dialog).pop(true);
                          return;
                        }
                      } catch (failure) {
                        error = failure;
                      }
                      if (context.mounted) redraw(() => busy = false);
                    },
            ),
          ],
        ),
      ),
    ),
  );
  return done == true;
}

class LedgerFormError extends StatelessWidget {
  const LedgerFormError(this.message, {super.key});
  final String message;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: LedgerSpace.xs),
    child: Semantics(
      liveRegion: true,
      child: Text(message, style: LedgerType.label(context.tones.warm)),
    ),
  );
}

String managementProblem(AppLocalizations strings, Object error) =>
    switch (error) {
      PrivacyInput(:final message) => message,
      PrivacyAuthentication(:final result) =>
        result < 0 ? strings.retryPasswordLater : strings.wrongPassword,
      LedgerException(code: LedgerError.invalidBudget) => strings.budgetInvalid,
      LedgerException(code: LedgerError.overlappingBudget) =>
        strings.budgetConflict,
      LedgerException(code: LedgerError.incompatibleMove) =>
        strings.moveEntriesError,
      LedgerException(code: LedgerError.linkedTransaction) =>
        strings.movementProtected,
      LedgerException(
        code: LedgerError.invalidManagement ||
            LedgerError.currencyScaleMismatch,
      ) ||
      FormatException() ||
      ArgumentError() => strings.managementError,
      _ => ledgerProblem(strings, error),
    };
