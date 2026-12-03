import 'dart:io';

import 'package:accounting/app/bootstrap/app.dart';
import 'package:accounting/app/bootstrap/ledger_storage.dart';
import 'package:accounting/app/router/app_router.dart';
import 'package:accounting/app/theme/visual_settings.dart';
import 'package:accounting/core/database/ledger_database.dart';
import 'package:accounting/design_system/ledger_dialog.dart';
import 'package:accounting/features/backup/application/backup_actions.dart';
import 'package:accounting/features/import_export/domain/import_sheet.dart';
import 'package:accounting/features/ledger/data/drift_ledger_repository.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import '../test/support/ledger_fixture.dart';
import 'support/device_screen.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('import UI overwrites an existing bill and repairs an invalid row', (
    tester,
  ) async {
    final parent = await androidLedgerDirectory();
    final directory = await parent.createTemp('import-qa-');
    final db = LedgerDatabase.open(
      File.fromUri(directory.uri.resolve('ledger.sqlite')),
    );
    final fixture = await LedgerFixture.create(db);
    final repo = fixture.repo;
    final book = fixture.book.id;
    await repo.activateBook(book);
    const header = '交易时间,交易类型,交易对方,商品,收/支,金额(元),支付方式,当前状态,交易单号,商户单号,备注';
    const first =
        '2026-01-01 10:00:00,商户消费,Synthetic Store,,支出,10.00,QA cash,支付成功,QA-1,,';
    const second =
        '2026-01-01 11:00:00,商户消费,Synthetic Store,,支出,invalid,QA cash,支付成功,QA-2,,';
    final initial = parseCsv('$header\n$first\n$second');
    final prepared = await repo.prepareImport(
      book,
      parseEntries(initial, suggestedMapping(initial), fixture.book.currency),
      (
        account: fixture.cash.id,
        expense: fixture.food.id,
        income: fixture.salary.id,
      ),
    );
    await repo.commitImport(prepared);
    final id = (await repo.list(book)).single.cursor.id;
    final input = File.fromUri(directory.uri.resolve('test.csv'));
    await input.writeAsString(
      '$header\n${first.replaceFirst('10.00,', '12.00,')}\n$second',
    );
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(documentsChannel, (call) async {
      if (call.method == 'openNamed') {
        return {
          'path': input.path,
          'name': 'Synthetic QA.csv',
          'bytes': await input.length(),
        };
      }
      return null;
    });
    try {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ledgerDatabaseProvider.overrideWithValue(db),
            initialLocationProvider.overrideWithValue('/data-exchange'),
            deviceAppearanceProvider.overrideWith(
              (ref) async => (accent: null, lowMemory: true),
            ),
          ],
          child: const AccountingApp(locale: Locale('zh')),
        ),
      );
      final screen = DeviceScreen(tester);
      await screen.tap(find.text('选择账单文件'));
      await screen.see(find.textContaining('Synthetic QA.csv'));
      await screen.tap(find.text('重复账单处理'));
      await screen.tap(find.text('覆盖已有账单'));
      await screen.tap(find.text('第 3 行'));
      await screen.tap(find.text('编辑账单'));
      final amountField = find.descendant(
        of: find.byWidgetPredicate(
          (widget) => widget is LedgerTextField && widget.label == '金额列',
        ),
        matching: find.byType(EditableText),
      );
      await tester.ensureVisible(amountField);
      await tester.enterText(amountField, '5.50');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await screen.tap(find.text('预览导入').last);
      await screen.tap(find.text('导入已预览账单'));
      await screen.tap(find.text('导入已预览账单').last);
      await screen.see(find.textContaining('覆盖 1'));
      expect((await repo.list(book)), hasLength(2));
      expect((await repo.find(id))!.plan.postings.first.minor, -1200);
      expect((await repo.balance(fixture.cash.id)).minor, BigInt.from(-1750));
      expect(await repo.checkIntegrity(), isEmpty);
    } finally {
      messenger.setMockMethodCallHandler(documentsChannel, null);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await db.close();
      await directory.delete(recursive: true);
    }
  });
}
