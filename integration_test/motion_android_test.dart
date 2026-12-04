import 'package:accounting/app/router/ledger_shared_surface.dart';

import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:accounting/app/bootstrap/app.dart';
import 'package:accounting/app/bootstrap/ledger_storage.dart';
import 'package:accounting/app/router/ledger_transition.dart'
    show LedgerSheetHandle;
import 'package:accounting/app/theme/visual_settings.dart';
import 'package:accounting/core/database/ledger_database.dart';
import 'package:accounting/core/money/money.dart';
import 'package:accounting/design_system/amount_keypad.dart';
import 'package:accounting/design_system/components.dart';
import 'package:accounting/design_system/elastic_card.dart';
import 'package:accounting/design_system/glass/ledger_dock.dart';
import 'package:accounting/design_system/tokens.dart';
import 'package:accounting/features/ledger/application/extension_actions.dart';
import 'package:accounting/features/ledger/application/ledger_view_models.dart';
import 'package:accounting/features/ledger/data/drift_ledger_repository.dart';
import 'package:accounting/features/ledger/domain/ledger.dart';
import 'package:accounting/features/ledger/presentation/budget_page.dart';
import 'package:accounting/features/ledger/presentation/entry_details_page.dart';
import 'package:accounting/features/ledger/presentation/ledger_pages.dart';
import 'package:accounting/features/ledger/presentation/statistics_page.dart';
import 'package:flutter/scheduler.dart';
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
    final detailsGate = Completer<void>();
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
          overrides: [
            ledgerDatabaseProvider.overrideWithValue(database),
            ledgerDetailsProvider.overrideWith((ref, id) async {
              ref.watch(ledgerRevisionProvider);
              final repo = ref.watch(ledgerRepositoryProvider);
              await detailsGate.future;
              return repo.find(id);
            }),
          ],
          child: RepaintBoundary(
            key: surface,
            child: const AccountingApp(locale: Locale('zh')),
          ),
        ),
      );
      await screen.see(
        find.text('还没有账单'),
        timeout: const Duration(seconds: 45),
      );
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
          find.descendant(of: dock, matching: find.text(label));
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

      final row = find.descendant(
        of: find.byType(LedgerOption),
        matching: find.text('−¥12.50'),
      );
      await screen.see(row);
      await tester.ensureVisible(row);
      await tester.pumpAndSettle();
      final shared = find.byWidgetPredicate(
        (widget) =>
            widget is LedgerSharedSurface &&
            widget.origin != null &&
            widget.progress < 1,
      );
      final openingFrame = find.byWidgetPredicate(
        (widget) =>
            widget is LedgerSharedSurface &&
            widget.origin?.available == true &&
            widget.progress > 0 &&
            widget.progress < 1,
      );
      final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
      final framePolicy = binding.framePolicy;
      final previousDilation = timeDilation;
      binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.onlyPumps;
      // Leave time to sample a moving frame on a software-rendered emulator.
      timeDilation = 10;
      try {
        await tester.tap(row.hitTestable());
        await tester.tap(row.hitTestable());
        final deadline = Stopwatch()..start();
        while (openingFrame.evaluate().isEmpty &&
            deadline.elapsed < const Duration(seconds: 2)) {
          await tester.pump(const Duration(milliseconds: 8));
          if (scale == 0 &&
              find.byType(LiveEntryDetailsPage).evaluate().isNotEmpty) {
            break;
          }
        }
      } finally {
        timeDilation = previousDilation;
        binding.framePolicy = framePolicy;
      }
      await screen.see(find.byType(LiveEntryDetailsPage));
      if (scale > 0) {
        final route = tester.widget<LedgerSharedSurface>(
          find.byType(LedgerSharedSurface),
        );
        expect(
          openingFrame,
          findsOneWidget,
          reason:
              'origin available: ${route.origin?.available}, progress: ${route.progress}',
        );
        final anchors = tester.widgetList<LedgerSharedElement>(
          find.descendant(
            of: find.byType(LiveEntryDetailsPage),
            matching: find.byType(LedgerSharedElement),
          ),
        );
        expect(
          anchors
              .where((anchor) => anchor.destination)
              .map((anchor) => anchor.slot),
          containsAll([
            LedgerSharedSlot.badge,
            LedgerSharedSlot.category,
            LedgerSharedSlot.amount,
          ]),
        );
        expect(find.byType(Hero), findsNothing);
        await shot('container-opening', settle: false);
      }
      detailsGate.complete();
      await tester.pumpAndSettle();
      await screen.see(find.text('编辑账单'));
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

      final copy = find.text('复制账单');
      await tester.ensureVisible(row);
      await tester.pumpAndSettle();
      final hold = await tester.startGesture(
        tester.getCenter(row.hitTestable()),
      );
      try {
        await screen.see(copy, timeout: const Duration(seconds: 20));
      } finally {
        await hold.up();
      }
      await tester.pumpAndSettle();
      expect(find.byType(LiveEntryDetailsPage), findsNothing);
      expect(find.text('修改分类'), findsOneWidget);
      await shot('entry-context-menu');
      final menu = ModalRoute.of(tester.element(copy))!;
      expect(await tester.binding.handlePopRoute(), isTrue);
      await tester.pumpAndSettle();
      await menu.completed.timeout(const Duration(seconds: 15));
      expect(copy, findsNothing);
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

  testWidgets('Android elastic cards across tabs preserve taps and scrolling', (
    tester,
  ) async {
    final parent = await androidLedgerDirectory();
    final temporary = await parent.createTemp('elastic-card-qa-');
    final database = LedgerDatabase.open(
      File.fromUri(temporary.uri.resolve('test.sqlite')),
    );
    final screen = DeviceScreen(tester);
    final surface = GlobalKey();
    Future<void> shot(String name) => qaScreenshot(
      tester,
      surface,
      parent,
      'elastic-card-$name.png',
      enabled: const bool.fromEnvironment('MOTION_SCREENSHOTS'),
    );
    try {
      final repo = DriftLedgerRepository(database);
      final catalog = await repo.openCatalog(defaultCatalog('zh'));
      final cash = catalog.accounts.first;
      final category = catalog.categories.values.firstWhere(
        (category) => category.kind == CategoryKind.expense,
      );
      final now = DateTime.now();
      for (var index = 0; index < 14; index++) {
        await repo.post(
          bookId: catalog.book.id,
          occurredAt: now.subtract(Duration(minutes: index)),
          memo: '弹性卡片滚动合成样本 $index',
          draft: CashFlow.expense(
            AccountAmount(cash.id, Money(cash.currency, 100)),
            [(categoryId: category.id, minor: 100)],
          ),
        );
      }
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ledgerDatabaseProvider.overrideWithValue(database),
            systemMotionScaleProvider.overrideWith((_) => Stream.value(1.0)),
          ],
          child: RepaintBoundary(
            key: surface,
            child: const AccountingApp(locale: Locale('zh')),
          ),
        ),
      );
      final cards = find.byType(ElasticCard);
      final budget = find.descendant(of: cards, matching: find.text('预算'));
      await screen.see(budget);
      final ref = ProviderScope.containerOf(tester.element(cards.first));
      final original = ref.read(visualSettingsProvider);
      final appearance = ref.read(visualSettingsProvider.notifier);
      try {
        await appearance.configure(
          appearance: Appearance.light,
          reduceMotion: false,
        );
        await tester.pumpAndSettle();
        final budgetStart = tester.getCenter(budget);
        final drag = await tester.startGesture(budgetStart);
        await drag.moveBy(const Offset(95, 12));
        await tester.pumpAndSettle();
        expect(tester.getCenter(budget).dx, greaterThan(budgetStart.dx + 2));
        await shot('budget-drag');
        await drag.up();
        await tester.pumpAndSettle();
        expect(find.byType(LedgerBudgetPage), findsNothing);
        expect(tester.getCenter(budget), budgetStart);
        await screen.tap(budget);
        await screen.see(find.byType(LedgerBudgetPage));
        await screen.tap(labeled('返回'));
        await screen.see(budget);

        final scroll = tester.state<ScrollableState>(
          find.byType(Scrollable).first,
        );
        final before = scroll.position.minScrollExtent;
        scroll.position.jumpTo(before);
        await tester.pumpAndSettle();
        await tester.dragFrom(
          tester.getCenter(cards.first),
          const Offset(0, -125),
        );
        await tester.pumpAndSettle();
        expect(scroll.position.pixels, greaterThan(before + 50));
        expect(find.byType(LedgerBudgetPage), findsNothing);
        await shot('scrolled');
        scroll.position.jumpTo(before);

        await appearance.configure(
          appearance: Appearance.dark,
          reduceMotion: true,
        );
        await tester.pumpAndSettle();
        final reducedStart = tester.getCenter(budget);
        final reducedDrag = await tester.startGesture(reducedStart);
        await reducedDrag.moveBy(const Offset(95, 0));
        await tester.pumpAndSettle();
        expect(tester.getCenter(budget), reducedStart);
        await reducedDrag.up();
        expect(find.byType(LedgerBudgetPage), findsNothing);
        await shot('dark-reduced');
        await appearance.configure(
          appearance: Appearance.light,
          reduceMotion: false,
        );
        final dock = find.byType(LedgerDock);
        for (final (tab, name) in [('统计', 'statistics'), ('资产', 'assets')]) {
          await screen.tap(
            find.descendant(of: dock, matching: find.text(tab)).first,
          );
          final overview = find.byType(LedgerBalancePanel);
          await screen.see(overview);
          final detail = find
              .descendant(
                of: overview,
                matching: find.byType(LedgerMotionAmount),
              )
              .first;
          final origin = tester.getCenter(detail);
          final hold = await tester.startGesture(origin);
          await tester.pump(
            LedgerMotion.cardHold + const Duration(milliseconds: 50),
          );
          await hold.moveBy(const Offset(85, 65));
          await tester.pumpAndSettle();
          final pulled = tester.getCenter(detail);
          expect(pulled.dx, greaterThan(origin.dx + 3));
          expect(pulled.dy, greaterThan(origin.dy + 2));
          await shot('$name-drag');
          await hold.moveTo(origin - const Offset(85, 65));
          await tester.pumpAndSettle();
          expect(tester.getCenter(detail).dx, lessThan(origin.dx - 3));
          await hold.cancel();
          await tester.pumpAndSettle();
          expect(tester.getCenter(detail), origin);
          await shot('$name-restored');
        }
        expect(tester.takeException(), isNull);
      } finally {
        await appearance.configure(
          appearance: original.appearance,
          reduceMotion: original.reduceMotion,
        );
      }
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await database.close();
      await temporary.delete(recursive: true);
    }
  });
}
