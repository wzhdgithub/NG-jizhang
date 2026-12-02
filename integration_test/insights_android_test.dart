import 'dart:io';

import 'package:accounting/app/bootstrap/app.dart';
import 'package:accounting/app/bootstrap/ledger_storage.dart';
import 'package:accounting/app/theme/visual_settings.dart';
import 'package:accounting/core/database/ledger_database.dart';
import 'package:accounting/core/money/money.dart';
import 'package:accounting/design_system/glass/ledger_dock.dart';
import 'package:accounting/features/ledger/application/ledger_view_models.dart';
import 'package:accounting/features/ledger/data/drift_ledger_repository.dart';
import 'package:accounting/features/ledger/domain/ledger.dart';
import 'package:accounting/features/ledger/domain/ledger_management.dart';
import 'package:accounting/features/ledger/presentation/budget_page.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'support/device_screen.dart';
import 'support/qa_screenshot.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'Android reports drill into actual bills and a new bill updates the active budget',
    (tester) async {
      final folder = await (await androidLedgerDirectory()).createTemp(
        'stage05-test-',
      );
      final db = LedgerDatabase.open(
        File.fromUri(folder.uri.resolve('qa.sqlite')),
      );
      final repo = DriftLedgerRepository(db);
      final screen = DeviceScreen(tester);
      final surface = GlobalKey();
      Future<void> screenshot(String name) => qaScreenshot(
        tester,
        surface,
        folder.parent,
        "phase05-$name.png",
        enabled: const bool.fromEnvironment('INSIGHT_SCREENSHOTS'),
      );
      Finder dock(String label) => find.descendant(
        of: find.byType(LedgerDock),
        matching: find.text(label),
      );
      try {
        final catalog = await repo.openCatalog(
          defaultCatalog('zh'),
          initialWalletTypes: defaultWalletTypes,
        );
        final book = catalog.book;
        final cash = catalog.accounts.first;
        final credit = catalog.accounts.last;
        final food = catalog.categories.values.firstWhere(
          (category) => category.kind == CategoryKind.expense,
        );
        final now = DateTime.now();
        await repo.post(
          bookId: book.id,
          occurredAt: now,
          memo: '阶段05统计合成支出',
          draft: CashFlow.expense(
            AccountAmount(cash.id, Money(cash.currency, 1000)),
            [(categoryId: food.id, minor: 1000)],
          ),
        );
        await repo.post(
          bookId: book.id,
          occurredAt: now,
          memo: '阶段05合成转账',
          draft: Transfer(
            from: AccountAmount(cash.id, Money(cash.currency, 200)),
            to: AccountAmount(credit.id, Money(credit.currency, 200)),
          ),
        );
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              ledgerDatabaseProvider.overrideWithValue(db),
              deviceAppearanceProvider.overrideWith(
                (ref) async => (accent: null, lowMemory: true),
              ),
            ],
            child: RepaintBoundary(
              key: surface,
              child: const AccountingApp(locale: Locale('zh')),
            ),
          ),
        );

        await screen.see(find.text('阶段05统计合成支出'));
        await screenshot('product-home');
        await screen.tap(dock('统计'));
        await screen.see(find.text('期间结余'));
        await screenshot('product-statistics');
        await screen.see(find.text('−¥10.00'));
        await screen.see(find.byType(LineChart));
        await tester.ensureVisible(find.byType(LineChart).first);
        await tester.pumpAndSettle();
        await screenshot('report-trend');
        final pie = find.byType(PieChart).first;
        await screen.see(pie);
        await tester.ensureVisible(pie);
        await tester.pumpAndSettle();
        await screenshot('report-categories');
        await tester.tapAt(tester.getCenter(pie) + const Offset(53, 5));
        await tester.pumpAndSettle();
        await screen.see(find.text('查账'));
        await screen.see(find.text('阶段05统计合成支出'));
        expect(find.text('阶段05合成转账'), findsNothing);
        await screen.tap(find.text('阶段05统计合成支出'));
        await screenshot('product-detail');
        await screen.tap(labeled('返回'));
        await screen.tap(labeled('返回'));
        final period = find.text(insightRangeLabel(calendarMonth(now)));
        await tester.scrollUntilVisible(
          period,
          -380,
          scrollable: find.byType(Scrollable).first,
        );
        await screen.tap(period);
        await screen.tap(find.text('年度报告'));
        await screen.tap(find.text('确定'));
        await screen.see(find.textContaining('-01-01 –'));
        await screen.tap(dock('账单'));

        await screen.tap(find.text('预算'));
        await screen.tap(labeled('新建预算'));
        await tester.enterText(find.byType(EditableText).first, '12');
        await screen.tap(find.text('确定'));
        await screen.see(find.text('¥2.00'));
        await screen.tap(labeled('返回'));
        await screen.tap(labeled('记一笔'));
        await screen.typeAmount('4');
        await screen.tap(find.text('保存账单'));
        await screen.see(find.textContaining('预算已超支'));
        await screen.tap(find.text('预算'));
        await screen.see(find.text('−¥2.00'));
        await screenshot('budget-overspent');
        final status = (await repo.budgets(book.id, DateTime.now())).single;
        expect(status.spent, BigInt.from(1400));
        expect(status.plan.minor, 1200);
        expect(status.remaining, -BigInt.from(200));

        await screen.tap(find.text('删除预算'));
        await screen.tap(find.text('删除预算').last);
        expect(await repo.budgets(book.id, DateTime.now()), isEmpty);
        expect((await repo.totals(book.id)).expense, BigInt.from(1400));
        expect(await repo.checkIntegrity(), isEmpty);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await db.close();
        await folder.delete(recursive: true);
      }
    },
  );
}
