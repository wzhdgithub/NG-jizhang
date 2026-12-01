import 'dart:io';

import 'package:accounting/app/bootstrap/app.dart';
import 'package:accounting/app/bootstrap/ledger_storage.dart';
import 'package:accounting/app/theme/visual_settings.dart';
import 'package:accounting/core/database/ledger_database.dart';
import 'package:accounting/core/money/money.dart';
import 'package:accounting/design_system/components.dart';
import 'package:accounting/design_system/glass/ledger_dock.dart';
import 'package:accounting/features/ledger/application/ledger_view_models.dart';
import 'package:accounting/features/ledger/data/drift_ledger_repository.dart';
import 'package:accounting/features/ledger/domain/ledger.dart';
import 'package:accounting/features/ledger/domain/ledger_management.dart';
import 'package:accounting/features/ledger/presentation/ledger_format.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'support/device_screen.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'Android calendar, bulk edit, tags, wallet repayment and book switch use private SQLite',
    (tester) async {
      final folder = await (await androidLedgerDirectory()).createTemp(
        'stage04-test-',
      );
      final db = LedgerDatabase.open(
        File.fromUri(folder.uri.resolve('test.sqlite')),
      );
      final repo = DriftLedgerRepository(db);
      final screen = DeviceScreen(tester);
      Finder dock(String label) => find.descendant(
        of: find.byType(LedgerDock),
        matching: find.text(label),
      );
      try {
        final seed = defaultCatalog('zh');
        final catalog = await repo.openCatalog((
          name: seed.name,
          currency: seed.currency,
          accounts: seed.accounts,
          categories: [],
        ), initialWalletTypes: defaultWalletTypes);
        final food = await repo.createCategory(
          bookId: catalog.book.id,
          name: '餐饮',
          kind: CategoryKind.expense,
        );
        final book = catalog.book;
        final cash = catalog.accounts.first;
        final credit = catalog.walletProfiles.values
            .singleWhere((item) => item.type == WalletType.creditCard)
            .account;
        final date = DateTime.now();
        final expense = await repo.post(
          bookId: book.id,
          occurredAt: date,
          memo: '阶段04原始备注',
          draft: CashFlow.expense(
            AccountAmount(cash.id, Money(cash.currency, 1250)),
            [(categoryId: food.id, minor: 1250)],
          ),
        );
        await repo.post(
          bookId: book.id,
          occurredAt: date,
          draft: BalanceEntry.opening(
            AccountAmount(credit.id, Money(credit.currency, 10000)),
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
            child: const AccountingApp(locale: Locale('zh')),
          ),
        );

        await screen.tap(labeled('日历'));
        await screen.tap(labeled(ledgerDay(date)));
        await screen.see(find.text('所选期间收支'));
        final calendarBill = find.text('阶段04原始备注');
        final browseScroll = find
            .descendant(
              of: find.byType(CustomScrollView),
              matching: find.byType(Scrollable),
            )
            .last;
        await tester.scrollUntilVisible(
          calendarBill,
          220,
          scrollable: browseScroll,
        );
        await screen.see(calendarBill.hitTestable());
        await tester.scrollUntilVisible(
          labeled('返回'),
          -320,
          scrollable: browseScroll,
        );
        await screen.tap(labeled('返回'));
        await screen.tap(labeled('搜索账单'));
        await screen.tap(find.text('搜索账单'));
        await tester.enterText(find.byType(EditableText), '阶段04原始备注');
        await screen.tap(find.text('确定'));
        await screen.tap(find.text('批量操作'));
        await screen.tap(find.byKey(ValueKey('browse-${expense.id}')));
        await screen.tap(find.text('已选 1'));
        await screen.tap(find.text('批量修改备注'));
        await tester.enterText(find.byType(EditableText), '阶段04新版备注');
        await screen.tap(find.text('确定'));
        await screen.see(find.text('更改已保存'));
        expect((await repo.find(expense.id))!.memo, '阶段04新版备注');

        await screen.tap(labeled('返回'));
        await screen.tap(dock('我的'));
        await screen.tap(find.text('分类管理'));
        await screen.tap(find.text('补充常用分类'));
        await screen.tap(find.text('确定'));
        await screen.see(find.text('已补充 61 个分类'));
        await screen.tap(find.text('补充常用分类'));
        await screen.tap(find.text('确定'));
        await screen.see(find.text('当前账本已有可补充的全部常用分类'));
        final recorded = (await repo.list(book.id))
            .singleWhere((entry) => entry.cursor.id == expense.id);
        expect(recorded.categoryId, food.id);
        await tester.scrollUntilVisible(
          labeled('新建分类'),
          -220,
          scrollable: find.byType(Scrollable).last,
        );
        await screen.tap(labeled('新建分类'));
        await tester.enterText(find.byType(EditableText).first, '阶段04二级分类');
        await screen.tap(find.text('上级分类 · 一级分类'));
        await screen.tap(find.text('餐饮').last);
        await screen.tap(find.text('确定'));
        await screen.see(find.text('阶段04二级分类'));
        final savedCategory = (await repo.categoryProfiles(book.id))
            .singleWhere((item) => item.category.name == '阶段04二级分类');
        expect(savedCategory.parentId, food.id);
        await screen.tap(labeled('返回'));
        await screen.tap(find.text('标签管理'));
        await screen.tap(labeled('新建标签'));
        await tester.enterText(find.byType(EditableText), '阶段04测试标签');
        await screen.tap(find.text('确定'));
        await screen.see(find.text('阶段04测试标签'));
        await screen.tap(labeled('返回'));
        await screen.tap(dock('账单'));
        await screen.tap(find.byKey(ValueKey(expense.id)));
        await screen.tap(find.text('修改标签'));
        await screen.tap(find.text('阶段04测试标签'));
        await screen.tap(find.text('确定'));
        await screen.see(find.text('阶段04测试标签'));
        expect((await repo.tagsForEntry(expense.id)).single.name, '阶段04测试标签');
        await screen.tap(labeled('返回'));

        await screen.tap(dock('资产'));
        await screen.tap(find.text('信用卡').first);
        await screen.tap(find.text('还款'));
        await screen.see(screen.expression);
        final editor = find.byKey(const ValueKey('entry-expression'));
        expect(tester.widget<Text>(editor).data, '¥0');
        await screen.typeAmount('4');
        await screen.tap(find.text('保存账单'));
        await screen.see(find.text('¥96.00'));
        expect((await repo.balance(credit.id)).minor, BigInt.from(9600));
        expect((await repo.totals(book.id)).expense, BigInt.from(1250));
        expect((await repo.totals(book.id)).income, BigInt.zero);
        await screen.tap(labeled('返回'));

        await tester.scrollUntilVisible(
          labeled('新建账户'),
          -260,
          scrollable: find.byType(Scrollable).last,
        );
        await screen.tap(labeled('新建账户'));
        await tester.enterText(find.byType(EditableText).first, '阶段04借入账户');
        await screen.tap(find.text('账户类型 · 现金'));
        await screen.tap(find.text('借入账户'));
        await tester.enterText(find.byType(EditableText).last, '80');
        await screen.tap(find.text('确定'));
        await screen.see(find.text('阶段04借入账户'));
        final borrowed = (await repo.wallets(book.id))
            .singleWhere((item) => item.type == WalletType.borrowed);
        expect(
          (await repo.balance(borrowed.account.id)).minor,
          BigInt.from(8000),
        );
        expect((await repo.totals(book.id)).expense, BigInt.from(1250));
        await screen.tap(find.text('阶段04借入账户'));
        await screen.tap(find.text('余额校准'));
        await tester.enterText(find.byType(EditableText).first, '70');
        await screen.tap(find.text('确定'));
        await screen.see(find.text('¥70.00'));
        expect(
          (await repo.balance(borrowed.account.id)).minor,
          BigInt.from(7000),
        );
        await screen.tap(labeled('返回'));

        await screen.tap(dock('我的'));
        await screen.tap(find.text('账本').first);
        await screen.tap(labeled('新建账本'));
        await tester.enterText(find.byType(EditableText), '阶段04测试账本');
        await screen.tap(find.text('确定'));
        expect(
          (await repo.openCatalog(defaultCatalog('zh'))).book.name,
          '阶段04测试账本',
        );
        await screen.see(
          find.descendant(
            of: find.byType(LedgerOption),
            matching: find.text('阶段04测试账本'),
          ),
        );
        await screen.see(labeled('返回').hitTestable());
        await screen.tap(labeled('返回'));
        await screen.tap(dock('账单'));
        await screen.see(find.text('阶段04测试账本'));
        await screen.see(find.text('还没有账单'));
        expect(
          (await repo.openCatalog(defaultCatalog('zh'))).book.name,
          '阶段04测试账本',
        );
        final target = await repo.openCatalog(defaultCatalog('zh'));
        expect(target.categories, hasLength(62));
        final destination = target.book;
        await screen.tap(labeled('搜索账单'));
        await screen.tap(find.text('批量操作'));
        await screen.tap(find.byKey(ValueKey('browse-${expense.id}')));
        await screen.tap(find.text('已选 1'));
        await screen.tap(find.text('迁移账单'));
        await screen.tap(find.text('阶段04测试账本'));
        await screen.tap(find.text('确定'));
        await screen.see(find.text('更改已保存'));
        expect((await repo.find(expense.id))!.deletedAt, isNotNull);
        final imported = (await repo.list(destination.id)).single;
        expect(imported.memo, '阶段04新版备注');
        expect(
          (await repo.tagsForEntry(imported.cursor.id)).single.name,
          '阶段04测试标签',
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
