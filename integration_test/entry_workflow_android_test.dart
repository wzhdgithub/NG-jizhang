import 'dart:io';

import 'package:accounting/app/bootstrap/app.dart';
import 'package:accounting/app/bootstrap/ledger_storage.dart';
import 'package:accounting/app/theme/visual_settings.dart';
import 'package:accounting/core/database/ledger_database.dart';
import 'package:accounting/design_system/components.dart';
import 'package:accounting/design_system/glass/ledger_dock.dart';
import 'package:accounting/features/ledger/data/drift_ledger_repository.dart';
import 'package:accounting/features/ledger/domain/ledger.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'the real Android editor uses private SQLite from draft to refund and recycle',
    (tester) async {
      final directory = await (await androidLedgerDirectory()).createTemp(
        'stage03-test-',
      );
      final db = LedgerDatabase.open(
        File.fromUri(directory.uri.resolve('test.sqlite')),
      );
      final repo = DriftLedgerRepository(db);
      final semantics = tester.ensureSemantics();
      final screen = _Screen(tester);
      try {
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

        await screen.see(find.text('还没有账单'));
        await screen.tap(find.text('记一笔').first);
        await screen.typeAmount('12.5');
        await screen.tap(
          find.descendant(
            of: find.byType(PageHeading).last,
            matching: _labeled('关闭'),
          ),
        );
        await screen.see(find.text('还没有账单'));
        await screen.tap(find.text('记一笔').first);
        await screen.see(find.text('已恢复草稿'));
        expect(screen.amount, '¥12.5');

        await screen.tap(find.text('备注'));
        await tester.enterText(find.byType(EditableText), '阶段03合成支出');
        await screen.tap(find.text('确定'));
        final entryTime = find
            .textContaining(RegExp(r'^\d{4}-\d{2}-\d{2} \d{2}:\d{2}$'))
            .first;
        await screen.tap(entryTime);
        final now = DateTime.now();
        final earlier = DateTime(
          now.year,
          now.month,
          now.day > 2 ? now.day - 2 : now.day,
          9,
          30,
        );
        final dateText =
            '${earlier.year}-${earlier.month.toString().padLeft(2, '0')}-${earlier.day.toString().padLeft(2, '0')} 09:30';
        await tester.enterText(find.byType(EditableText), dateText);
        await screen.tap(find.text('确定'));
        await screen.see(find.text(dateText));
        await screen.tap(find.text('保存并继续'));
        await screen.see(find.text('账单已保存'));
        expect(screen.amount, '¥0');

        await screen.tap(find.text('收入').last);
        await screen.typeAmount('21');
        await screen.tap(find.text('保存并继续'));
        await screen.see(find.text('账单已保存'));
        expect(screen.amount, '¥0');
        await screen.tap(find.text('转账').last);
        await screen.typeAmount('5');
        await screen.tap(find.text('保存账单'));
        await screen.see(find.text('阶段03合成支出'));

        final bookId = (await db.one('SELECT id FROM books'))!
            .read<String>('id');
        final saved = await repo.list(bookId);
        expect(
          saved.map((row) => row.kind),
          unorderedEquals([
            TransactionKind.expense,
            TransactionKind.income,
            TransactionKind.transfer,
          ]),
        );
        final expense = saved.singleWhere(
          (row) => row.kind == TransactionKind.expense,
        );
        expect(expense.cursor.occurredAt.toLocal(), earlier);
        expect(await repo.readEntryDraft(bookId, 'new'), isNull);

        await screen.tap(find.text('阶段03合成支出'));
        await screen.tap(find.text('编辑账单'));
        await screen.see(find.text('保存账单'));
        expect(screen.amount, '¥12.50');
        await screen.tap(_labeled('删除一位'));
        await screen.typeAmount('5');
        await screen.tap(find.text('保存账单'));
        await screen.see(find.text('¥12.55'));

        await screen.tap(find.text('退款'));
        await screen.see(find.textContaining('还可退款'));
        await screen.typeAmount('2');
        await screen.tap(find.text('保存账单'));
        await screen.see(find.text('账单详情'));
        final withRefund = await repo.list(bookId);
        final refund = withRefund.singleWhere(
          (row) => row.kind == TransactionKind.refund,
        );
        expect(
          (await repo.find(refund.cursor.id))!.plan.originalId,
          expense.cursor.id,
        );
        expect((await repo.totals(bookId)).expense, BigInt.from(1055));
        expect((await repo.totals(bookId)).income, BigInt.from(2100));

        await screen.tap(_labeled('返回'));
        await screen.tap(find.byKey(ValueKey(refund.cursor.id)));
        await screen.tap(find.text('删除账单'));
        await screen.tap(find.text('删除账单').last);
        await screen.tap(find.text('撤销删除'));
        await screen.see(find.text('账单已恢复'));
        expect((await repo.find(refund.cursor.id))!.deletedAt, isNull);

        await screen.tap(find.text('删除账单'));
        await screen.tap(find.text('删除账单').last);
        await screen.see(find.text('账单已移入回收站'));
        expect(
          (await repo.list(bookId, deleted: true)).single.cursor.id,
          refund.cursor.id,
        );
        await screen.tap(_labeled('返回'));
        await screen.tap(
          find.descendant(
            of: find.byType(LedgerDock),
            matching: find.text('我的'),
          ),
        );
        await screen.tap(find.text('回收站'));
        await screen.tap(find.byKey(ValueKey(refund.cursor.id)));
        await screen.tap(find.text('恢复账单'));
        await screen.see(find.text('账单已恢复'));
        expect(await repo.list(bookId, deleted: true), isEmpty);
        final totals = await repo.totals(bookId);
        expect(totals, (income: BigInt.from(2100), expense: BigInt.from(1055)));
        expect(await repo.checkIntegrity(), isEmpty);
      } finally {
        semantics.dispose();
        await tester.pumpWidget(const SizedBox.shrink());
        await db.close();
        await directory.delete(recursive: true);
      }
    },
  );
}

Finder _labeled(String label) => find.byWidgetPredicate(
  (widget) => widget is Semantics && widget.properties.label == label,
);

final class _Screen {
  _Screen(this.tester);
  final WidgetTester tester;

  Finder get expression => find.byKey(const ValueKey('entry-expression'));
  String? get amount => tester.widget<Text>(expression).data;

  Future<void> see(Finder match) async {
    final deadline = Stopwatch()..start();
    while (match.evaluate().isEmpty &&
        deadline.elapsed < const Duration(seconds: 8)) {
      await tester.pump(const Duration(milliseconds: 60));
      await Future<void>.delayed(const Duration(milliseconds: 35));
    }
    expect(match, findsWidgets);
  }

  Future<void> tap(Finder match) async {
    await see(match);
    await tester.ensureVisible(match.first);
    await tester.pumpAndSettle();
    await tester.tap(match.first);
    await tester.pumpAndSettle();
  }

  Future<void> typeAmount(String amount) async {
    await see(expression);
    for (final digit in amount.split('')) {
      await tap(find.text(digit));
    }
  }
}
