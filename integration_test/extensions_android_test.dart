import 'dart:io';

import 'package:accounting/app/bootstrap/app.dart';
import 'package:accounting/app/bootstrap/ledger_storage.dart';
import 'package:accounting/app/theme/visual_settings.dart';
import 'package:accounting/core/database/ledger_database.dart';
import 'package:accounting/features/ledger/data/drift_ledger_repository.dart';
import 'package:accounting/features/ledger/domain/ledger.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import '../test/support/ledger_fixture.dart';
import 'support/device_screen.dart';
import 'support/qa_screenshot.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'Android book splits expenses, reuses a template, posts a rule and records reimbursement',
    (tester) async {
      final parent = await androidLedgerDirectory();
      final directory = await parent.createTemp('phase06-test-');
      final db = LedgerDatabase.open(
        File.fromUri(directory.uri.resolve('ledger.sqlite')),
      );
      final screen = DeviceScreen(tester);
      final surface = GlobalKey();
      Future<void> screenshot(String name) => qaScreenshot(
        tester,
        surface,
        parent,
        'phase06-$name.png',
        enabled: const bool.fromEnvironment('CAPTURE_EXTENSIONS'),
      );
      try {
        final fixture = await LedgerFixture.create(db);
        final repo = fixture.repo;
        final book = fixture.book.id;
        await repo.activateBook(book);
        final bank = await repo.createAccount(
          bookId: book,
          name: 'QA receive',
          currency: fixture.cash.currency,
          kind: AccountKind.asset,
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

        await screen.tap(labeled('记一笔'));
        await screen.typeAmount('20');
        await screen.tap(find.text('拆分分类'));
        await tester.enterText(find.byType(EditableText).first, '12');
        await screen.tap(find.text('选择分类').last);
        await screen.tap(find.text(fixture.travel.name).last);
        await tester.enterText(find.byType(EditableText).last, '8');
        await screenshot('split');
        final confirmSplit = find.text('确定');
        await tester.ensureVisible(confirmSplit);
        await tester.pump(const Duration(milliseconds: 250));
        await tester.tap(confirmSplit.hitTestable());
        await screen.see(find.text('已拆分为 2 项'));
        await tester.pump(const Duration(milliseconds: 450));
        expect(find.text('拆分分类'), findsNothing);
        await screen.tap(find.text('保存账单'));
        final bill = (await repo.list(book)).single;
        expect(
          (await repo.find(bill.cursor.id))!.plan.allocations,
          hasLength(2),
        );
        await screen.tap(find.byKey(ValueKey(bill.cursor.id)));
        await screen.tap(find.text('记账工具'));
        await screen.tap(find.text('存为模板'));
        await tester.enterText(find.byType(EditableText).last, 'QA template');
        await screen.tap(find.text('确定'));

        await screen.tap(find.text('标为待报销'));
        await screen.tap(find.text('确定'));
        await screen.tap(find.text('登记报销到账'));
        await tester.enterText(find.byType(EditableText).last, '5');
        await screen.tap(find.textContaining('收款账户').last);
        await screen.tap(find.text(bank.name));
        await screen.tap(find.text('确定'));
        await screen.see(find.text('部分报销'));
        expect(
          (await repo.reimbursement(bill.cursor.id))!.remainingMinor,
          1500,
        );
        expect((await repo.balance(bank.id)).minor, BigInt.from(500));
        await screenshot('reimbursement');
        await screen.tap(find.text('新建周期规则'));
        await screen.tap(find.textContaining('下次记账').last);
        await screen.tap(find.text('昨天'));
        await screen.tap(find.text('确定').last);
        await screen.tap(find.text('确定'));
        expect(
          (await repo.recurringRules(book)).single.next.isAfter(DateTime.now()),
          isTrue,
        );
        expect(
          (await repo.list(book))
              .where((row) => row.kind == TransactionKind.expense),
          hasLength(2),
        );

        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        await screen.tap(labeled('记一笔'));
        await screen.tap(find.text('套用模板'));
        await screen.tap(find.text('QA template').last);
        await screen.tap(find.text('确定'));
        await screen.see(find.text('已拆分为 2 项'));
        await screenshot('template');
        await screen.tap(find.text('保存账单'));
        expect(
          (await repo.list(book))
              .where((row) => row.kind == TransactionKind.expense),
          hasLength(3),
        );
        expect(await repo.checkIntegrity(), isEmpty);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await db.close();
        await directory.delete(recursive: true);
      }
    },
  );
}
