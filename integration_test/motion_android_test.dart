import 'package:accounting/app/router/ledger_shared_surface.dart';

import 'dart:io';
import 'dart:ui' as ui;

import 'package:accounting/app/bootstrap/app.dart';
import 'package:accounting/app/bootstrap/ledger_storage.dart';
import 'package:accounting/app/router/ledger_transition.dart'
    show LedgerSheetHandle;
import 'package:accounting/app/theme/visual_settings.dart';
import 'package:accounting/core/database/ledger_database.dart';
import 'package:accounting/design_system/amount_keypad.dart';
import 'package:accounting/design_system/components.dart';
import 'package:accounting/design_system/glass/ledger_dock.dart';
import 'package:accounting/design_system/tokens.dart';
import 'package:accounting/features/ledger/application/extension_actions.dart';
import 'package:accounting/features/ledger/data/drift_ledger_repository.dart';
import 'package:accounting/features/ledger/presentation/entry_details_page.dart';
import 'package:accounting/features/ledger/presentation/ledger_details_route.dart';
import 'package:accounting/features/ledger/presentation/ledger_pages.dart';
import 'package:accounting/features/ledger/presentation/statistics_page.dart';
import 'package:flutter/services.dart';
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
    Future<void> shot(String name, {bool settle = true}) => qaScreenshot(
      tester,
      surface,
      parent,
      'motion-$name.png',
      enabled: const bool.fromEnvironment('MOTION_SCREENSHOTS'),
      settle: settle,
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

      Future<Object?> back(
        String method, [
        double? progress,
        int edge = 1,
      ]) async {
        final channel = SystemChannels.backGesture;
        final reply = await tester.binding.defaultBinaryMessenger
            .handlePlatformMessage(
              channel.name,
              channel.codec.encodeMethodCall(
                MethodCall(
                  method,
                  progress == null
                      ? null
                      : {
                          'progress': progress,
                          'swipeEdge': edge,
                          'touchOffset': [edge == 0 ? 1.0 : 359.0, 345.0],
                        },
                ),
              ),
              null,
            );
        return channel.codec.decodeEnvelope(reply!);
      }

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
      await shot('drawer-drag-mid', settle: false);
      await dismiss.cancel();
      await tester.pumpAndSettle();
      expect(tester.getCenter(handle).dy, closeTo(location.dy, 1));
      expect(screen.amount, '¥12.5');
      if (scale > 0) {
        expect(await back('startBackGesture', 0, 0), isTrue);
        await back('updateBackGestureProgress', .26, 0);
        await tester.pump();
        expect(tester.getCenter(handle).dy, greaterThan(location.dy + 40));
        await shot('drawer-predictive-mid', settle: false);
        await back('cancelBackGesture');
        await tester.pumpAndSettle();
        expect(tester.getCenter(handle).dy, closeTo(location.dy, 1));
        expect(screen.amount, '¥12.5');
        await shot('drawer-cancelled');
      }
      await screen.tap(find.text('保存账单'));
      await screen.tap(tab('账单'));
      expect(find.text('还没有账单'), findsNothing);
      await shot('home');

      final row = find
          .descendant(
            of: find.byType(LedgerOption),
            matching: find.text('−¥12.50'),
          )
          .first;
      await screen.see(row);
      await tester.ensureVisible(row);
      await tester.pumpAndSettle();
      final option = find.ancestor(
        of: row,
        matching: find.byType(LedgerOption),
      );
      final entryKey =
          tester.widget<LedgerOption>(option).key! as ValueKey<String>;
      final detailsData = ledgerDetailDataProvider(entryKey.value);
      final loaded = ref.listen(detailsData, (_, _) {});
      addTearDown(loaded.close);
      await ref.read(detailsData.future);
      await tester.tap(row.hitTestable());
      await tester.pump();
      await screen.see(find.byType(LiveEntryDetailsPage));
      await tester.pump(const Duration(milliseconds: 70));
      final shared = find.byWidgetPredicate(
        (widget) =>
            widget is LedgerSharedSurface &&
            widget.origin != null &&
            widget.progress < 1,
      );
      if (scale > 0) {
        final route = tester.widget<LedgerSharedSurface>(
          find.byType(LedgerSharedSurface),
        );
        expect(
          shared,
          findsOneWidget,
          reason:
              'origin available: ${route.origin?.available}, progress: ${route.progress}',
        );
        expect(find.byType(Hero), findsNothing);
        await shot('container-opening', settle: false);
      }
      await tester.pumpAndSettle();
      await screen.see(find.text('账单详情'));
      await shot('entry-detail');

      if (scale > 0) {
        expect(await back('startBackGesture', 0, 0), isTrue);
        await back('updateBackGestureProgress', .55);
        await tester.pump();
        expect(shared, findsOneWidget);
        await shot('container-predictive', settle: false);
        await back('cancelBackGesture');
        await tester.pumpAndSettle();
        expect(find.text('账单详情'), findsOneWidget);
        expect(shared, findsNothing);
        await shot('container-cancelled');
        expect(await back('startBackGesture', 0), isTrue);
        await back('updateBackGestureProgress', .40);
        await back('commitBackGesture');
        await tester.pumpAndSettle();
      } else {
        await screen.tap(labeled('返回'));
      }
      expect(shared, findsNothing);
      await screen.see(row);
      await shot('container-returned');

      await screen.tap(row);
      await screen.see(find.text('账单详情'));
      final bill = tester
          .widget<LiveEntryDetailsPage>(find.byType(LiveEntryDetailsPage))
          .id;
      final recorder = ui.PictureRecorder();
      ui.Canvas(recorder).drawColor(const Color(0xFF537C99), ui.BlendMode.src);
      final picture = recorder.endRecording();
      final synthetic = await picture.toImage(384, 256);
      picture.dispose();
      final png = (await synthetic.toByteData(format: ui.ImageByteFormat.png))!
          .buffer
          .asUint8List();
      synthetic.dispose();
      final repo = ref.read(ledgerRepositoryProvider);
      await repo.addAttachment(bill, (image: png, thumbnail: png));
      final id = (await repo.attachments(bill)).single.id;
      ref.invalidate(billAttachmentsProvider(bill));
      await screen.tap(find.byKey(ValueKey(id)));
      await screen.see(find.byType(InteractiveViewer));
      await shot('attachment-viewer');
      await screen.tap(labeled('返回'));
      await screen.see(find.byKey(ValueKey(id)));
      await screen.tap(labeled('返回'));
      await screen.see(row);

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
