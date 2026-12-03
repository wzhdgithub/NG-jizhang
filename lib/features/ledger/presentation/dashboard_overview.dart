import 'package:accounting/features/ledger/presentation/ledger_date_picker.dart';
import 'package:accounting/design_system/components.dart';
import 'package:accounting/design_system/tokens.dart';
import 'package:accounting/features/ledger/application/ledger_view_models.dart';
import 'package:accounting/features/ledger/domain/ledger.dart';
import 'package:accounting/features/ledger/presentation/budget_page.dart';
import 'package:accounting/features/ledger/presentation/ledger_format.dart';
import 'package:accounting/features/ledger/presentation/ledger_pages.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class DashboardOverview extends ConsumerWidget {
  const DashboardOverview({super.key, required this.book});
  final Book book;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.strings;
    final totals = ledgerMonthProvider(book.id);
    final now = DateTime.now();
    String value(BigInt minor) =>
        visibleLedgerMoney(context, book.currency, minor, strings.localeName);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LedgerResult(
          value: ref.watch(totals),
          retainOnRefresh: true,
          retry: () => ref.invalidate(totals),
          builder: (totals) => LedgerBalancePanel(
            label: strings.monthExpense,
            dense: true,
            elastic: true,
            caption: ledgerMonthLabel(now),
            value: value(totals.expense),
            breakdown: [
              (strings.monthIncome, value(totals.income)),
              (strings.periodBalance, value(totals.income - totals.expense)),
            ],
          ),
        ),
        const SizedBox(height: LedgerSpace.xs),
        BudgetShortcut(book: book, featured: true),
      ],
    );
  }
}
