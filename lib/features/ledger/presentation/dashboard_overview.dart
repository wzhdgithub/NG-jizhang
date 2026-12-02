import 'package:accounting/features/ledger/presentation/ledger_date_picker.dart';
import 'package:accounting/design_system/components.dart';
import 'package:accounting/design_system/tokens.dart';
import 'package:accounting/features/ledger/application/ledger_view_models.dart';
import 'package:accounting/features/ledger/domain/ledger.dart';
import 'package:accounting/features/ledger/presentation/budget_page.dart';
import 'package:accounting/features/ledger/presentation/ledger_format.dart';
import 'package:accounting/features/ledger/presentation/ledger_pages.dart';
import 'package:accounting/features/security/presentation/privacy_scope.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class DashboardOverview extends ConsumerWidget {
  const DashboardOverview({super.key, required this.book});
  final Book book;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.strings;
    final colors = context.tones;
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
          builder: (totals) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                spacing: LedgerSpace.xs,
                children: [
                  Text(
                    strings.monthExpense,
                    style: LedgerType.label(colors.muted),
                  ),
                  Text(
                    ledgerMonthLabel(now),
                    style: LedgerType.label(colors.muted),
                  ),
                ],
              ),
              const SizedBox(height: LedgerSpace.xxs),
              LedgerMotionAmount(
                value(totals.expense),
                animate: !AmountPrivacy.hides(context),
                style: LedgerType.amount(
                  colors.ink,
                  size: 34,
                  emphasized: true,
                ),
              ),
              const SizedBox(height: LedgerSpace.sm),
              LedgerMetrics(
                metrics: [
                  LedgerMetric(
                    strings.monthIncome,
                    value(totals.income),
                    tone: colors.positive,
                  ),
                  LedgerMetric(
                    strings.periodBalance,
                    value(totals.income - totals.expense),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: LedgerSpace.xs),
        const LedgerRule(),
        BudgetShortcut(book: book),
      ],
    );
  }
}
