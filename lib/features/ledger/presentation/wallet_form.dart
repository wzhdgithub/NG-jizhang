import 'package:accounting/core/money/money.dart';
import 'package:accounting/design_system/components.dart';
import 'package:accounting/design_system/settings_controls.dart';
import 'package:accounting/design_system/ledger_dialog.dart';
import 'package:accounting/design_system/motion_section.dart';
import 'package:accounting/design_system/tokens.dart';
import 'package:accounting/features/ledger/application/extension_actions.dart';
import 'package:accounting/features/ledger/application/management_view_models.dart';
import 'package:accounting/features/ledger/domain/ledger.dart';
import 'package:accounting/features/ledger/domain/ledger_management.dart';
import 'package:accounting/features/ledger/presentation/ledger_date_picker.dart';
import 'package:accounting/features/ledger/presentation/management_components.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

Future<void> showWalletForm(
  BuildContext context,
  WidgetRef ref,
  Book book, {
  WalletProfile? existing,
}) async {
  final strings = context.strings;
  final actions = ref.read(managementActionsProvider);
  var name = existing?.account.name ?? '';
  var type = existing?.type ?? WalletType.cash;
  var currency = existing?.account.currency ?? book.currency;
  var opening = '';
  var limit = _moneyText(currency, existing?.limitMinor);
  var statement = existing?.statementDay;
  var payment = existing?.paymentDay;
  var reminder = existing?.reminder ?? false;
  var archived = existing?.archived ?? false;
  final oldRate = existing?.valuationRate;
  var rate = oldRate == null
      ? ''
      : '${oldRate.numerator}/${oldRate.denominator}';
  const amountKeyboard = TextInputType.numberWithOptions(
    decimal: true,
    signed: true,
  );
  final types = WalletType.values.where(
    (item) => existing == null || item.side == existing.account.kind,
  );
  final saved = await showManagementForm(
    context,
    existing == null ? strings.newWallet : strings.editWallet,
    (dialog, redraw) => [
      LedgerTextField(
        label: strings.nameLabel,
        initial: name,
        onChanged: (next) => name = next,
      ),
      LedgerButton(
        label: '${strings.walletType} · ${walletLabel(strings, type)}',
        onPressed: () async {
          final selected = await selectLedgerOption(
            dialog,
            strings.walletType,
            types.map((item) => (item, walletLabel(strings, item))),
          );
          if (dialog.mounted && selected != null) redraw(() => type = selected);
        },
      ),
      LedgerButton(
        label: '${strings.walletCurrency} · ${currency.code}',
        onPressed: existing == null
            ? () async {
                final selected = await pickCurrency(dialog, currency);
                if (dialog.mounted && selected != null) {
                  redraw(() => currency = selected);
                }
              }
            : null,
      ),
      if (existing == null)
        LedgerTextField(
          label: strings.openingAmount,
          initial: opening,
          onChanged: (next) => opening = next,
          sensitiveAmount: true,
          keyboard: amountKeyboard,
        ),
      LedgerSection(
        key: const ValueKey('wallet-valuation'),
        child: currency == book.currency
            ? null
            : LedgerTextField(
                label:
                    '${strings.valuationQuote} · ${currency.code} → ${book.currency.code}',
                initial: rate,
                onChanged: (next) => rate = next,
              ),
      ),
      LedgerSection(
        key: const ValueKey('wallet-credit'),
        child: type.revolving
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: LedgerSpace.sm,
                children: [
                  LedgerTextField(
                    label: strings.creditLimit,
                    initial: limit,
                    onChanged: (next) => limit = next,
                    sensitiveAmount: true,
                    keyboard: amountKeyboard,
                  ),
                  LedgerButton(
                    label:
                        "${strings.statementDay} · ${statement ?? strings.dateUnset}",
                    onPressed: () async {
                      final selection = await pickLedgerDayOfMonth(
                        dialog,
                        strings.statementDay,
                        statement,
                      );
                      if (dialog.mounted && selection != null) {
                        redraw(() => statement = selection.day);
                      }
                    },
                  ),
                  LedgerButton(
                    label:
                        "${strings.paymentDay} · ${payment ?? strings.dateUnset}",
                    onPressed: () async {
                      final selection = await pickLedgerDayOfMonth(
                        dialog,
                        strings.paymentDay,
                        payment,
                      );
                      if (dialog.mounted && selection != null) {
                        redraw(() {
                          payment = selection.day;
                          if (payment == null) reminder = false;
                        });
                      }
                    },
                  ),
                  LedgerSwitch(
                    strings.paymentReminder,
                    value: reminder,
                    onChanged: (value) async {
                      if (!value || payment != null) {
                        redraw(() => reminder = value);
                        return;
                      }
                      final selection = await pickLedgerDayOfMonth(
                        dialog,
                        strings.paymentDay,
                        null,
                      );
                      if (dialog.mounted && selection?.day != null) {
                        redraw(() {
                          payment = selection!.day;
                          reminder = true;
                        });
                      }
                    },
                  ),
                ],
              )
            : null,
      ),
      if (existing != null)
        LedgerSwitch(
          strings.archiveItem,
          value: archived,
          onChanged: (value) => redraw(() => archived = value),
        ),
    ],
    () => actions.saveWallet(
      bookId: book.id,
      id: existing?.account.id,
      currency: currency,
      opening: opening.trim().isEmpty
          ? null
          : Money.parse(currency, opening.trim()),
      settings: WalletSettings(
        name: name,
        type: type,
        archived: archived,
        limitMinor: !type.revolving || limit.trim().isEmpty
            ? null
            : Money.parse(currency, limit.trim()).minor,
        statementDay: type.revolving ? statement : null,
        paymentDay: type.revolving ? payment : null,
        reminder: type.revolving && reminder,
        valuationRate: currency == book.currency || rate.trim().isEmpty
            ? null
            : _parseRate(rate.trim()),
      ),
    ),
  );
  if (saved &&
      context.mounted &&
      type.revolving &&
      reminder &&
      !archived &&
      existing?.reminder != true &&
      ref.read(productionRecurringProvider)) {
    // Permission is requested only after this wallet preference is saved.
    try {
      await recurringChannel.invokeMethod<void>('requestNotifications');
    } catch (_) {
      // The setting remains visible even if Android declines the request.
    }
  }
}

String _moneyText(Currency currency, int? minor) =>
    minor == null ? '' : Money(currency, minor).toDecimal();

ExchangeRate _parseRate(String value) {
  if (value.length > 80) {
    throw const FormatException('Exchange rate is too long');
  }
  final parts = value.split('/');
  if (parts.length == 2) {
    return ExchangeRate(BigInt.parse(parts.first), BigInt.parse(parts.last));
  }
  return ExchangeRate.parse(value);
}
