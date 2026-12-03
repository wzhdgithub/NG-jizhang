import 'package:accounting/core/money/money.dart';
import 'package:accounting/design_system/components.dart';
import 'package:accounting/design_system/settings_controls.dart';
import 'package:accounting/design_system/ledger_dialog.dart';
import 'package:accounting/design_system/ledger_glyphs.dart';
import 'package:accounting/design_system/motion_section.dart';
import 'package:accounting/design_system/tokens.dart';
import 'package:accounting/features/ledger/application/insight_view_models.dart';
import 'package:accounting/features/ledger/application/ledger_view_models.dart';
import 'package:accounting/features/ledger/data/drift_ledger_repository.dart';
import 'package:accounting/features/ledger/domain/insight_models.dart';
import 'package:accounting/features/ledger/domain/ledger.dart';
import 'package:accounting/features/ledger/domain/ledger_management.dart';
import 'package:accounting/features/ledger/presentation/ledger_date_picker.dart';
import 'package:accounting/features/ledger/presentation/ledger_format.dart';
import 'package:accounting/features/ledger/presentation/ledger_pages.dart';
import 'package:accounting/features/ledger/presentation/management_components.dart';
import 'package:accounting/features/security/presentation/privacy_scope.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

class LedgerBudgetPage extends ConsumerWidget {
  const LedgerBudgetPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.strings;
    final request = ledgerCatalogProvider(strings.localeName);
    final catalog = ref.watch(request);
    return LedgerScroll(
      children: [
        PageHeading(
          title: strings.ledgerBudget,
          eyebrow: catalog.value?.book.name,
          onBack: () => ledgerBack(context),
          action: catalog.value == null
              ? null
              : LedgerIconButton(
                  label: strings.newBudget,
                  glyph: LedgerGlyphs.add,
                  onPressed: () => _edit(context, ref, catalog.value!),
                ),
        ),
        LedgerResult(
          value: catalog,
          retry: () => ref.invalidate(request),
          builder: (catalog) => _BudgetList(catalog: catalog),
        ),
      ],
    );
  }
}

class _BudgetList extends ConsumerWidget {
  const _BudgetList({required this.catalog});
  final LedgerCatalog catalog;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.strings;
    final provider = budgetsProvider(catalog.book.id);
    final now = DateTime.now();
    return LedgerResult(
      value: ref.watch(provider),
      retainOnRefresh: true,
      retry: () => ref.invalidate(provider),
      builder: (budgets) {
        final sections = {
          strings.budgetActive: budgets.where(
            (item) => isBudgetActive(item, now),
          ),
          strings.budgetScheduled: budgets.where(
            (item) => now.isBefore(item.plan.range.start),
          ),
          strings.budgetHistory: budgets.where(
            (item) => !now.isBefore(item.plan.range.end),
          ),
        };
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (budgets.isEmpty) Text(strings.budgetEmpty),
            for (final section in sections.entries)
              if (section.value.isNotEmpty) ...[
                SectionHeading(section.key),
                for (final item in section.value) ...[
                  _BudgetDetails(
                    key: ValueKey(item.plan.id),
                    item: item,
                    catalog: catalog,
                    onEdit: () => _edit(context, ref, catalog, item.plan),
                    onRemove: () => showManagementForm(
                      context,
                      strings.deleteBudget,
                      (_, _) => [Text(strings.deleteBudgetPrompt)],
                      () => ref.read(budgetActionsProvider).remove(item.plan),
                      submitLabel: strings.deleteBudget,
                      danger: true,
                    ),
                  ),
                  const SizedBox(height: LedgerSpace.lg),
                ],
              ],
          ],
        );
      },
    );
  }
}

class BudgetShortcut extends ConsumerWidget {
  const BudgetShortcut({super.key, required this.book, this.featured = false});
  final Book book;
  final bool featured;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.strings;
    final budgets = ref.watch(budgetsProvider(book.id));
    final data = budgets.value ?? const <BudgetStatus>[];
    final now = DateTime.now();
    final active = data.where((item) => isBudgetActive(item, now));
    final total = active
        .where((item) => item.plan.monthly && item.plan.categoryId == null)
        .firstOrNull;
    final colors = context.tones;
    String money(BigInt minor) =>
        visibleLedgerMoney(context, book.currency, minor, strings.localeName);
    final available = total == null
        ? null
        : BigInt.from(total.plan.minor) + total.carried;
    final payment = total == null ? null : money(total.remaining);
    final option = LedgerOption(
      title: strings.ledgerBudget,
      subtitle: budgets.hasError
          ? strings.loadFailure
          : total == null
          ? null
          : featured
          ? null
          : '${strings.budgetRemaining} · $payment',
      glyph: LedgerGlyphs.target,
      trailing: featured && payment != null
          ? Flexible(
              child: LedgerMotionAmount(
                payment,
                style: LedgerType.amount(
                  !AmountPrivacy.hides(context) && total!.remaining.isNegative
                      ? colors.warm
                      : colors.positive,
                ),
                textAlign: TextAlign.end,
                animate: !AmountPrivacy.hides(context),
              ),
            )
          : null,
      chevronWithTrailing: true,
      showPressEffect: !featured,
      onPressed: () => context.push('/budget'),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (featured)
          LedgerPanel(
            elasticStrength: .85,
            inset: const EdgeInsets.symmetric(
              horizontal: LedgerSpace.sm,
              vertical: LedgerSpace.xs,
            ),
            child: Column(
              children: [
                option,
                if (total != null)
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: LedgerSpace.xxs,
                    ),
                    child: Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: Wrap(
                        spacing: LedgerSpace.xxs,
                        runSpacing: LedgerSpace.xxs,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            strings.budgetSpent,
                            style: LedgerType.label(colors.muted),
                          ),
                          LedgerMotionAmount(
                            money(total.spent),
                            style: LedgerType.label(colors.muted),
                            animate: !AmountPrivacy.hides(context),
                          ),
                          Text('/', style: LedgerType.label(colors.muted)),
                          LedgerMotionAmount(
                            money(available!),
                            style: LedgerType.label(colors.muted),
                            animate: !AmountPrivacy.hides(context),
                          ),
                        ],
                      ),
                    ),
                  ),
                if (total != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 4, 4, 4),
                    child: BudgetProgress(
                      spent: total.spent,
                      total: available!,
                      overspent: total.remaining.isNegative,
                    ),
                  ),
              ],
            ),
          )
        else
          option,
        BudgetOverrunNotice(active: active),
      ],
    );
  }
}

class BudgetOverrunNotice extends StatelessWidget {
  const BudgetOverrunNotice({super.key, required this.active});
  final Iterable<BudgetStatus> active;

  @override
  Widget build(BuildContext context) {
    if (AmountPrivacy.hides(context)) return const SizedBox.shrink();
    final strings = context.strings;
    final names = active
        .where((item) => item.remaining.isNegative)
        .map((item) => item.category ?? strings.totalBudget)
        .toSet();
    return LedgerSection(
      child: LedgerMotionSwap(
        alignment: AlignmentDirectional.centerStart,
        child: names.isEmpty
            ? const SizedBox.shrink()
            : LedgerFormError(
                "${strings.budgetOverspent} · ${names.join(' · ')}",
                key: ValueKey(names.join('·')),
              ),
      ),
    );
  }
}

bool isBudgetActive(BudgetStatus item, DateTime now) =>
    !now.isBefore(item.plan.range.start) && now.isBefore(item.plan.range.end);

class _BudgetDetails extends StatelessWidget {
  const _BudgetDetails({
    super.key,
    required this.item,
    required this.catalog,
    required this.onEdit,
    required this.onRemove,
  });
  final BudgetStatus item;
  final LedgerCatalog catalog;
  final VoidCallback onEdit;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final plan = item.plan;
    final range = plan.range;
    final available = BigInt.from(plan.minor) + item.carried;
    String amount(BigInt minor) => visibleLedgerMoney(
      context,
      catalog.book.currency,
      minor,
      strings.localeName,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeading(item.category ?? strings.totalBudget),
        Text(
          "${plan.monthly ? strings.monthlyBudget : strings.customBudget} · ${insightRangeLabel(range)}",
          style: LedgerType.label(context.tones.muted),
        ),
        const SizedBox(height: LedgerSpace.sm),
        BudgetProgress(
          spent: item.spent,
          total: available,
          overspent: item.remaining.isNegative,
        ),
        if (item.remaining.isNegative && !AmountPrivacy.hides(context))
          LedgerFormError(strings.budgetOverspent),
        const SizedBox(height: LedgerSpace.sm),
        LedgerMetrics(
          metrics: [
            LedgerMetric(strings.budgetSpent, amount(item.spent)),
            LedgerMetric(strings.budgetAvailable, amount(available)),
            LedgerMetric(strings.budgetRemaining, amount(item.remaining)),
            if (plan.rollover)
              LedgerMetric(strings.budgetCarry, amount(item.carried)),
            if (item.daysLeft > 0)
              LedgerMetric(strings.budgetDaily, amount(item.daily)),
          ],
        ),
        const SizedBox(height: LedgerSpace.sm),
        Wrap(
          spacing: LedgerSpace.xs,
          runSpacing: LedgerSpace.xs,
          children: [
            LedgerButton(label: strings.editBudget, onPressed: onEdit),
            LedgerButton(
              label: strings.reportSegment,
              onPressed: () => context.push(
                '/activity',
                extra: ActivityFilter(
                  bookId: plan.bookId,
                  range: range,
                  flow: CategoryKind.expense,
                  categoryId: plan.categoryId,
                  rawCategory:
                      catalog.categoryProfiles[plan.categoryId]?.mergedId !=
                      null,
                ),
              ),
            ),
            LedgerButton(
              label: strings.deleteBudget,
              onPressed: onRemove,
              danger: true,
            ),
          ],
        ),
      ],
    );
  }
}

class BudgetProgress extends StatelessWidget {
  const BudgetProgress({
    super.key,
    required this.spent,
    required this.total,
    required this.overspent,
  });
  final BigInt spent;
  final BigInt total;
  final bool overspent;

  @override
  Widget build(BuildContext context) {
    if (AmountPrivacy.hides(context)) return const SizedBox.shrink();
    final limit = spent.isNegative
        ? BigInt.zero
        : spent > total
        ? total
        : spent;
    final parts = total <= BigInt.zero
        ? (spent > BigInt.zero ? BigInt.from(10000) : BigInt.zero)
        : limit * BigInt.from(10000) ~/ total;
    final duration = LedgerMotion.duration(context, LedgerMotion.standard);
    return Semantics(
      label: context.strings.budgetExecution,
      value: "${parts ~/ BigInt.from(100)}%",
      child: ClipRRect(
        borderRadius: LedgerSpace.pill,
        child: ColoredBox(
          color: context.tones.line,
          child: SizedBox(
            height: 7,
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: parts.toInt() / 10000),
                duration: duration,
                curve: LedgerMotion.enter,
                builder: (context, width, child) => FractionallySizedBox(
                  widthFactor: width,
                  heightFactor: 1,
                  child: child,
                ),
                child: AnimatedContainer(
                  duration: duration,
                  curve: LedgerMotion.enter,
                  color: overspent ? context.tones.warm : context.tones.accent,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

Future<void> _edit(
  BuildContext context,
  WidgetRef ref,
  LedgerCatalog catalog, [
  BudgetPlan? plan,
]) async {
  final strings = context.strings;
  final currency = catalog.book.currency;
  final actions = ref.read(budgetActionsProvider);
  final now = DateTime.now();
  var monthly = plan?.monthly ?? true;
  var month = plan?.range.start ?? now;
  var customRange = plan?.range ?? calendarDay(now);
  var amount = plan == null ? '' : Money(currency, plan.minor).toDecimal();
  var category = plan?.categoryId ?? '';
  var rollover = plan?.rollover ?? false;
  await showManagementForm(
    context,
    plan == null ? strings.newBudget : strings.editBudget,
    (dialog, redraw) => [
      LedgerSegments(
        values: [(true, strings.monthlyBudget), (false, strings.customBudget)],
        value: monthly,
        onChanged: (value) => redraw(() => monthly = value),
      ),
      LedgerButton(
        label: catalog.categories[category]?.name ?? strings.totalBudget,
        onPressed: () async {
          final result = await selectLedgerOption(
            dialog,
            strings.budgetChooseScope,
            [
              ('', strings.totalBudget),
              for (final item in catalog.categoryProfiles.values)
                if (item.category.kind == CategoryKind.expense &&
                    (!item.archived || item.category.id == plan?.categoryId))
                  (item.category.id, item.category.name),
            ],
          );
          if (dialog.mounted && result != null) redraw(() => category = result);
        },
      ),
      LedgerTextField(
        label: strings.budgetAmount,
        initial: amount,
        onChanged: (next) => amount = next,
        sensitiveAmount: true,
        keyboard: const TextInputType.numberWithOptions(decimal: true),
      ),
      if (monthly) ...[
        LedgerButton(
          key: const ValueKey('budget-month'),
          label: ledgerMonthLabel(month),
          onPressed: () async {
            final selection = await pickLedgerPeriod(
              dialog,
              month,
              yearly: false,
              title: strings.budgetMonth,
            );
            if (dialog.mounted && selection != null) {
              redraw(() => month = selection);
            }
          },
        ),
        LedgerSwitch(
          strings.budgetRollover,
          value: rollover,
          onChanged: (value) => redraw(() => rollover = value),
        ),
      ] else ...[
        LedgerButton(
          key: const ValueKey('budget-range'),
          label: insightRangeLabel(customRange),
          onPressed: () async {
            final selection = await pickLedgerRange(
              dialog,
              initial: customRange,
            );
            if (dialog.mounted && selection != null) {
              redraw(() => customRange = selection);
            }
          },
        ),
      ],
    ],
    () async {
      final range = monthly ? calendarMonth(month) : customRange;
      await actions.save(
        bookId: catalog.book.id,
        categoryId: category.isEmpty ? null : category,
        range: range,
        minor: Money.parse(currency, amount.trim()).minor,
        monthly: monthly,
        rollover: monthly && rollover,
        previous: plan,
      );
    },
  );
}

String insightRangeLabel(DateRange range) {
  final start = ledgerDay(range.start);
  final end = ledgerDay(civilShift(range.end, -1));
  return start == end ? start : '$start – $end';
}
