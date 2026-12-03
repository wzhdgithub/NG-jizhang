import 'dart:io';

import 'package:accounting/app/bootstrap/app.dart';
import 'package:accounting/app/bootstrap/ledger_storage.dart';
import 'package:accounting/core/database/ledger_database.dart';
import 'package:accounting/design_system/glass/ledger_dock.dart';
import 'package:accounting/design_system/components.dart';
import 'package:accounting/features/auto_entry/data/capture_inbox.dart';
import 'package:accounting/features/auto_entry/domain/capture_candidate.dart';
import 'package:accounting/features/ledger/domain/ledger.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'support/device_screen.dart';
import 'support/qa_screenshot.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'fresh ledger reaches every profile group and adapts in dark mode',
    (tester) async {
      final directory = await androidLedgerDirectory();
      final temporary = await directory.createTemp('product-audit-');
      final database = LedgerDatabase.open(
        File.fromUri(temporary.uri.resolve('ledger.sqlite')),
      );
      final surface = GlobalKey();
      final screen = DeviceScreen(tester);
      Future<void> shot(String name) => qaScreenshot(
        tester,
        surface,
        directory,
        'product-audit-$name.png',
        enabled: const bool.fromEnvironment('PRODUCT_AUDIT_SCREENSHOTS'),
      );

      try {
        final now = DateTime.now();
        await CaptureInbox(database).stage([
          (
            fingerprint: 'a' * 64,
            source: CaptureSource.ocr,
            kind: TransactionKind.expense,
            minor: 12345,
            occurredAt: now,
            capturedAt: now,
          ),
        ], consent: false);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [ledgerDatabaseProvider.overrideWithValue(database)],
            child: RepaintBoundary(
              key: surface,
              child: const AccountingApp(locale: Locale('zh')),
            ),
          ),
        );
        await screen.see(find.text('还没有账单'));
        Finder destination(String label) => find
            .descendant(of: find.byType(LedgerDock), matching: find.text(label))
            .first;
        final header = find
            .descendant(
              of: find.byType(SliverPersistentHeader),
              matching: find.byType(ColoredBox),
            )
            .first;
        final initialTop = tester.getTopLeft(header).dy;
        final initialExtent = tester.getSize(header).height;
        await shot('empty-home');
        void checkTopBar() {
          expect(tester.getTopLeft(header).dy, initialTop);
          expect(tester.getSize(header).height, initialExtent);
        }

        Future<void> scrollPrimary(String name) async {
          final scroll = find.byType(Scrollable).first;
          final position = tester.state<ScrollableState>(scroll).position;
          if (position.maxScrollExtent < initialExtent) return;
          await tester.fling(scroll, const Offset(0, -160), 1350);
          await tester.pumpAndSettle();
          expect(tester.getTopLeft(header).dy, initialTop);
          expect(tester.getSize(header).height, lessThan(initialExtent));
          await shot('$name-collapsed');
          position.jumpTo(0);
          await tester.pumpAndSettle();
          checkTopBar();
        }

        await screen.tap(destination('统计'));
        checkTopBar();
        await shot('empty-statistics');
        await scrollPrimary('statistics');
        await screen.tap(find.text('同期对比'));
        await screen.see(find.text('较上一期'));
        await screen.tap(find.text('同期对比'));
        await screen.tap(destination('资产'));
        checkTopBar();
        await shot('empty-assets');
        await scrollPrimary('assets');
        await screen.tap(destination('我的'));
        checkTopBar();
        await screen.see(find.text('账本与预算'));
        await screen.see(find.text('1 笔账单待确认'));
        expect(find.text('识图与待确认'), findsOneWidget);
        await shot('profile');
        await scrollPrimary('profile');

        const routeLabels = [
          '预算',
          '账本',
          '分类管理',
          '标签管理',
          '识图与待确认',
          '周期账单',
          '快捷模板',
          '报销管理',
          '隐私与安全',
          '备份与数据迁移',
          'WebDAV 云备份与同步',
          '账单导入导出',
          'Android 系统集成',
          '关于软件',
        ];
        for (final (index, label) in routeLabels.indexed) {
          await screen.tap(
            find.descendant(
              of: find.byType(LedgerOption),
              matching: find.text(label),
            ),
          );
          await screen.see(
            find.descendant(
              of: find.byType(PageHeading),
              matching: find.text(label == 'WebDAV 云备份与同步' ? '云备份与同步' : label),
            ),
          );
          final child = switch (label) {
            'WebDAV 云备份与同步' => '连接设置',
            '关于软件' => '开源许可证',
            _ => null,
          };
          if (child != null) {
            await screen.tap(find.text(child));
            await shot('nested-${index + 1}');
            await screen.tap(labeled('返回'));
          }
          final back = labeled('返回');
          final backPosition = tester.getTopLeft(back);
          final scroll = find.byType(Scrollable).first;
          await tester.drag(scroll, const Offset(0, -170));
          await tester.pumpAndSettle();
          expect(back.hitTestable(), findsOneWidget);
          expect(tester.getTopLeft(back), backPosition);
          await shot('route-${index + 1}');
          await screen.tap(back);
        }

        await screen.tap(find.text('外观'));
        await screen.tap(find.text('深色'));
        await shot('appearance-dark');
        await screen.tap(labeled('返回'));
        await screen.tap(destination('账单'));
        checkTopBar();
        await shot('empty-home-dark');
        await screen.tap(labeled('搜索账单'));
        await shot('search-dark');
        await screen.tap(labeled('返回'));
        await screen.tap(labeled('记一笔'));
        await screen.see(screen.expression);
        await shot('quick-entry-dark');
        await screen.tap(labeled('关闭'));
        expect(tester.takeException(), isNull);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await database.close();
        await temporary.delete(recursive: true);
      }
    },
  );
}
