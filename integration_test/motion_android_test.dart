import 'dart:io';

import 'package:accounting/app/bootstrap/app.dart';
import 'package:accounting/app/bootstrap/ledger_storage.dart';
import 'package:accounting/app/router/ledger_transition.dart';
import 'package:accounting/app/theme/visual_settings.dart';
import 'package:accounting/core/database/ledger_database.dart';
import 'package:accounting/design_system/amount_keypad.dart';
import 'package:accounting/design_system/glass/ledger_dock.dart';
import 'package:accounting/design_system/tokens.dart';
import 'package:accounting/features/ledger/presentation/ledger_pages.dart';
import 'package:accounting/features/ledger/presentation/statistics_page.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'support/device_screen.dart';
import 'support/qa_screenshot.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Android duration scale, drag cancellation and rapid entry', (
    tester,
  ) async {
    final parent = await androidLedgerDirectory();
    final temporary = await parent.createTemp('motion-qa-');
    final database = LedgerDatabase.open(
      File.fromUri(temporary.uri.resolve('test.sqlite')),
    );
    final surface = GlobalKey();
    final screen = DeviceScreen(tester);
    Future<void> shot(String name) => qaScreenshot(
      tester,
      surface,
      parent,
      'motion-$name.png',
      enabled: const bool.fromEnvironment('MOTION_SCREENSHOTS'),
    );

    try {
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
      final dock = find.byType(LedgerDock);
      final context = tester.element(dock);
      final ref = ProviderScope.containerOf(context);
      final scale = await ref.read(systemMotionScaleProvider.future);
      const expected = String.fromEnvironment('MOTION_EXPECTED_SCALE');
      if (expected.isNotEmpty) expect(scale, double.parse(expected));
      await tester.pumpAndSettle();
      expect(
        LedgerMotion.duration(context, LedgerMotion.standard),
        LedgerMotion.standard * scale,
      );

      Finder tab(String label) =>
          find.descendant(of: dock, matching: find.text(label)).first;
      final start = tester.getCenter(tab('账单'));
      final end = tester.getCenter(tab('统计'));
      final drag = await tester.startGesture(start);
      await tester.pump(const Duration(milliseconds: 560));
      await drag.moveTo(end);
      await tester.pump();
      await drag.cancel();
      await tester.pumpAndSettle();
      expect(find.byType(LiveDashboardPage), findsOneWidget);
      final committed = await tester.startGesture(start);
      await tester.pump(const Duration(milliseconds: 560));
      await committed.moveTo(end);
      await tester.pump();
      expect(find.byType(LiveDashboardPage), findsOneWidget);
      await committed.up();
      await tester.pumpAndSettle();
      expect(find.byType(StatisticsPage), findsOneWidget);

      await screen.tap(labeled('记一笔'));
      await screen.see(screen.expression);
      for (final key in ['1', '2', '.', '5']) {
        await tester.tap(
          find
              .descendant(
                of: find.byType(AmountKeypad),
                matching: find.text(key),
              )
              .hitTestable(),
        );
        await tester.pump();
      }
      expect(screen.amount, '¥12.5');
      await shot('rapid-entry');
      final handle = find.byType(LedgerSheetHandle);
      final location = tester.getCenter(handle);
      final dismiss = await tester.startGesture(location);
      await dismiss.moveBy(const Offset(0, 26));
      await dismiss.moveBy(const Offset(0, 108));
      await tester.pump();
      await dismiss.cancel();
      await tester.pumpAndSettle();
      expect(tester.getCenter(handle).dy, closeTo(location.dy, 1));
      expect(screen.amount, '¥12.5');
      await screen.tap(find.text('保存账单'));
      await screen.tap(tab('账单'));
      expect(find.text('还没有账单'), findsNothing);
      await shot('home');

      await ref
          .read(visualSettingsProvider.notifier)
          .configure(appearance: Appearance.dark, reduceMotion: true);
      await tester.pumpAndSettle();
      expect(
        LedgerMotion.duration(context, LedgerMotion.standard),
        Duration.zero,
      );
      await shot('dark-reduced');
      expect(tester.takeException(), isNull);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await database.close();
      await temporary.delete(recursive: true);
    }
  });
}
