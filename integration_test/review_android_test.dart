import 'dart:io';

import 'package:accounting/app/bootstrap/app.dart';
import 'package:accounting/app/bootstrap/ledger_storage.dart';
import 'package:accounting/app/theme/visual_settings.dart';
import 'package:accounting/core/database/ledger_database.dart';
import 'package:accounting/core/money/money.dart';
import 'package:accounting/features/ledger/application/ledger_view_models.dart';
import 'package:accounting/features/ledger/data/drift_ledger_repository.dart';
import 'package:accounting/features/ledger/domain/insight_models.dart';
import 'package:accounting/features/ledger/domain/ledger.dart';
import 'package:accounting/features/ledger/presentation/ledger_format.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'support/device_screen.dart';
import 'support/qa_screenshot.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'review workflow shows exact daily totals and saves a child category and selected date',
    (tester) async {
      final folder = await (await androidLedgerDirectory()).createTemp(
        'phase05-review-test-',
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
        'phase05-review-$name.png',
        enabled: const bool.fromEnvironment('REVIEW_SCREENSHOTS'),
      );
      try {
        final catalog = await repo.openCatalog(
          defaultCatalog('zh'),
          initialWalletTypes: defaultWalletTypes,
        );
        final book = catalog.book;
        final cash = catalog.accounts.first;
        final food = catalog.categories.values.firstWhere(
          (item) => item.kind == CategoryKind.expense,
        );
        final income = catalog.categories.values.firstWhere(
          (item) => item.kind == CategoryKind.income,
        );
        final breakfast = catalog.categoryProfiles.values.singleWhere(
          (item) => item.parentId == food.id && item.category.name == '早餐',
        );
        final now = DateTime.now();
        final yesterday = civilShift(now, -1);
        Future<void> post(
          int amount,
          Category category,
          DateTime at,
          String memo,
        ) {
          final money = AccountAmount(cash.id, Money(cash.currency, amount));
          final split = [(categoryId: category.id, minor: amount)];
          return repo.post(
            bookId: book.id,
            occurredAt: at,
            memo: memo,
            draft: category.kind == CategoryKind.expense
                ? CashFlow.expense(money, split)
                : CashFlow.income(money, split),
          );
        }

        await post(245000, income, now, '验收合成 · 收入');
        await post(1800, food, now, '验收合成 · 午餐');
        await post(600, breakfast.category, yesterday, '验收合成 · 早餐');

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

        await screen.see(find.text('本月支出'));
        await screen.see(find.text('支出 ¥18.00'));
        await screen.see(find.text('收入 ¥2,450.00'));
        await screenshot('home');
        await screen.tap(find.text('记一笔'));
        expect(find.text('1').hitTestable(), findsOneWidget);
        await screen.typeAmount('1÷0');
        await screen.see(find.text('请输入有效金额'));
        for (var digit = 0; digit < 3; digit++) {
          await screen.tap(labeled('删除一位'));
        }
        expect(screen.amount, '¥0');
        await screen.see(find.text('居住'));
        await screenshot('categories');
        await screen.tap(find.text('餐饮').last);
        await screen.tap(find.text('早餐').last);
        await screen.typeAmount('8.80');
        final categoryScroll = find.ancestor(
          of: find.text('早餐').last,
          matching: find.byType(Scrollable),
        );
        tester.state<ScrollableState>(categoryScroll.first).position.jumpTo(0);
        await tester.pumpAndSettle();
        await screenshot('entry');

        await screen.tap(
          find.textContaining(RegExp(r'^\d{4}-\d{2}-\d{2} \d{2}:\d{2}$')).last,
        );
        if (now.month != yesterday.month) await screen.tap(labeled('上月'));
        await screen.tap(labeled(ledgerDay(yesterday)));
        await screen.tap(find.textContaining('设置时间'));
        final wheels = find.byType(ListWheelScrollView);
        await screen.see(wheels);
        (tester.widget<ListWheelScrollView>(wheels.first).controller!
                as FixedExtentScrollController)
            .jumpToItem(10);
        (tester.widget<ListWheelScrollView>(wheels.last).controller!
                as FixedExtentScrollController)
            .jumpToItem(15);
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('确定'));
        await tester.pumpAndSettle();
        await screenshot('date');
        final preferences = ProviderScope.containerOf(
          surface.currentContext!,
          listen: false,
        ).read(visualSettingsProvider.notifier);
        preferences.configure(appearance: Appearance.dark, reduceMotion: true);
        await tester.pumpAndSettle();
        await screenshot('date-dark');
        await screen.tap(find.text('确定'));
        await screen.tap(find.text('保存账单'));
        await screen.see(find.text('支出 ¥14.80'));

        final entries = await repo.list(book.id);
        final saved = entries.singleWhere(
          (item) => item.amount?.minor.abs() == 880,
        );
        expect(saved.categoryId, breakfast.category.id);
        expect(
          saved.cursor.occurredAt.toLocal(),
          DateTime(yesterday.year, yesterday.month, yesterday.day, 10, 15),
        );
        expect(await repo.checkIntegrity(), isEmpty);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await db.close();
        await folder.delete(recursive: true);
      }
    },
  );
}
