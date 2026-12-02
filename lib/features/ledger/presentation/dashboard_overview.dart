import 'package:accounting/design_system/components.dart';
import 'package:accounting/design_system/ledger_glyphs.dart';
import 'package:accounting/design_system/tokens.dart';
import 'package:accounting/features/ledger/application/insight_view_models.dart';
import 'package:accounting/features/ledger/application/ledger_view_models.dart';
import 'package:accounting/features/ledger/domain/insight_models.dart';
import 'package:accounting/features/ledger/domain/ledger.dart';
import 'package:accounting/features/ledger/presentation/budget_page.dart';
import 'package:accounting/features/ledger/presentation/ledger_format.dart';
import 'package:accounting/features/ledger/presentation/ledger_pages.dart';
import 'package:accounting/features/security/presentation/privacy_scope.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

class DashboardOverview extends ConsumerWidget {
  const DashboardOverview({super.key, required this.book});
  final Book book;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.strings;
    final colors = context.tones;
    final totals = ledgerMonthProvider(book.id);
    final budgets = ref.watch(budgetsProvider(book.id));
    final now = DateTime.now();
    final active = (budgets.value ?? const <BudgetStatus>[]).where(
      (item) => isBudgetActive(item, now),
    );
    final monthly = active
        .where((item) => item.plan.monthly && item.plan.categoryId == null)
        .firstOrNull;
    String value(BigInt minor) =>
        visibleLedgerMoney(context, book.currency, minor, strings.localeName);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LedgerResult(
          value: ref.watch(totals),
          retainOnRefresh: true,
          retry: () => ref.invalidate(totals),
          builder: (totals) => DecoratedBox(
            decoration: BoxDecoration(
              color: colors.balance,
              borderRadius: LedgerSpace.panel,
            ),
            child: Padding(
              padding: const EdgeInsets.all(LedgerSpace.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    strings.monthExpense,
                    style: LedgerType.label(colors.balanceMuted),
                  ),
                  const SizedBox(height: LedgerSpace.xxs),
                  LedgerMotionAmount(
                    value(totals.expense),
                    animate: !AmountPrivacy.hides(context),
                    style: LedgerType.amount(
                      colors.balanceInk,
                      size: 33,
                      emphasized: true,
                    ),
                  ),
                  const SizedBox(height: LedgerSpace.md),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      const gap = LedgerSpace.xs;
                      final wideLabels =
                          MediaQuery.textScalerOf(context).scale(12) > 17 ||
                          constraints.maxWidth < 244;
                      final columnWidth =
                          (constraints.maxWidth -
                              (wideLabels ? gap : gap * 2)) /
                          (wideLabels ? 2 : 3);
                      return Wrap(
                        spacing: gap,
                        runSpacing: gap,
                        children: [
                          SizedBox(
                            width: columnWidth,
                            child: _OverviewMetric(
                              label: strings.monthIncome,
                              value: value(totals.income),
                            ),
                          ),
                          SizedBox(
                            width: columnWidth,
                            child: _OverviewMetric(
                              label: strings.netCash,
                              value: value(totals.income - totals.expense),
                            ),
                          ),
                          SizedBox(
                            width: columnWidth,
                            child: _OverviewMetric(
                              label: strings.ledgerBudget,
                              value: monthly == null
                                  ? strings.dateUnset
                                  : value(monthly.remaining),
                              onPressed: () => context.push('/budget'),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
        BudgetOverrunNotice(active: active),
        const SizedBox(height: LedgerSpace.sm),
        LedgerButton(
          label: strings.quickEntry,
          primary: true,
          glyph: LedgerGlyphs.add,
          onPressed: () => context.push('/entry'),
        ),
      ],
    );
  }
}

class _OverviewMetric extends StatelessWidget {
  const _OverviewMetric({
    required this.label,
    required this.value,
    this.onPressed,
  });
  final String label;
  final String value;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = context.tones;
    final content = Padding(
      padding: const EdgeInsets.fromLTRB(6, 6, 4, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: LedgerType.label(colors.balanceMuted)),
          const SizedBox(height: LedgerSpace.xxs),
          LedgerMotionAmount(
            value,
            style: LedgerType.amount(colors.balanceInk, size: 14),
            animate: !AmountPrivacy.hides(context),
          ),
        ],
      ),
    );
    if (onPressed == null) return content;
    return prism.PressSurface(
      fill: colors.balanceInk.withValues(alpha: .12),
      shape: RoundedRectangleBorder(borderRadius: LedgerSpace.tile),
      minimum: const BoxConstraints(minHeight: LedgerSpace.controlHeight),
      onPressed: onPressed,
      child: content,
    );
  }
}
