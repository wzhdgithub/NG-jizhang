import 'package:accounting/app/bootstrap/app.dart';
import 'package:accounting/app/router/app_router.dart';
import 'package:accounting/app/router/ledger_transition.dart';
import 'package:accounting/app/theme/visual_settings.dart';
import 'package:accounting/design_system/glass/ledger_dock.dart';
import 'package:accounting/design_system/components.dart';
import 'package:accounting/design_system/glass/glass_playground_page.dart';
import 'package:accounting/design_system/ledger_dialog.dart';
import 'package:accounting/design_system/tokens.dart';
import 'package:accounting/features/prototype/accounts/accounts_page.dart';
import 'package:accounting/features/prototype/insights/insights_page.dart';
import 'package:accounting/features/prototype/ledger/dashboard_page.dart';
import 'package:accounting/features/prototype/profile/profile_page.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

Future<void> _start(
  WidgetTester tester, {
  Locale locale = const Locale('zh'),
  String location = '/',
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        prototypeModeProvider.overrideWithValue(true),
        initialLocationProvider.overrideWithValue(location),
        deviceAppearanceProvider.overrideWith(
          (ref) async => (accent: const Color(0xFF527D98), lowMemory: false),
        ),
      ],
      child: AccountingApp(locale: locale),
    ),
  );
  await tester.pumpAndSettle();
}

Finder _dockText(String label) => find
    .descendant(of: find.byType(LedgerDock), matching: find.text(label))
    .first;

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'extreme formatted amounts keep sign and fractional digits on one line',
    (tester) async {
      final semantics = tester.ensureSemantics();
      try {
        const amount = '−USD 9,223,372,036,854,775,807.05';
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: MediaQuery(
              data: const MediaQueryData(textScaler: TextScaler.linear(2)),
              child: Center(
                child: SizedBox(
                  width: 105,
                  child: LedgerMotionAmount(
                    amount,
                    style: LedgerType.amount(const Color(0xFF10241B)),
                    textAlign: TextAlign.end,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final text = tester.widget<Text>(find.text(amount));
        expect(find.bySemanticsLabel(amount), findsOneWidget);
        expect(text.maxLines, 1);
        expect(text.softWrap, isFalse);
        expect(text.style?.fontFamily, LedgerType.family);
        expect(
          tester.getRect(find.text(amount)).width,
          lessThanOrEqualTo(105.1),
        );
        expect(tester.takeException(), isNull);
      } finally {
        semantics.dispose();
      }
    },
  );

  testWidgets('retains branch state and commits a held drag on release', (
    tester,
  ) async {
    await _start(tester);
    expect(find.byType(DashboardPage), findsOneWidget);
    await _tap(tester, find.text('日历'));
    final dock = tester.element(_dockText('账单'));

    final start = tester.getCenter(_dockText('账单'));
    final end = tester.getCenter(_dockText('统计'));
    final gesture = await tester.startGesture(start);
    await tester.pump(const Duration(milliseconds: 560));
    await gesture.moveTo(end);
    await tester.pump(const Duration(milliseconds: 220));
    expect(find.byType(DashboardPage), findsOneWidget);
    await gesture.up();
    await tester.pumpAndSettle();

    expect(find.byType(InsightsPage), findsOneWidget);
    expect(tester.element(_dockText('账单')), same(dock));
    await _tap(tester, _dockText('资产'));
    expect(find.byType(AccountsPage), findsOneWidget);
    await _tap(tester, _dockText('我的'));
    expect(find.byType(ProfilePage), findsOneWidget);
    await _tap(tester, _dockText('账单'));
    expect(find.text('11 月'), findsWidgets);
    expect(find.text('30'), findsOneWidget);
  });

  testWidgets(
    'shows quick entry and returns feedback without adding an entry',
    (tester) async {
      await _start(tester);
      await _tap(tester, find.bySemanticsLabel('记一笔'));
      expect(find.text('原型 · 不保存账单'), findsOneWidget);
      for (final key in ['7', '.', '2', '5']) {
        await _tap(tester, find.text(key));
      }
      expect(find.text('¥7.25'), findsOneWidget);
      await _tap(tester, find.text('完成预览'));
      expect(find.text('已完成原型预览'), findsOneWidget);
      expect(find.text('−¥7.25'), findsNothing);
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(find.text('已完成原型预览'), findsNothing);
    },
  );

  testWidgets('resizes for keyboard and filters localized sample entries', (
    tester,
  ) async {
    await _start(tester, locale: const Locale('en'));
    expect(find.text('Everyday ledger'), findsOneWidget);
    tester.view.viewInsets = const FakeViewPadding(bottom: 180);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpAndSettle();
    expect(find.byType(LedgerDock), findsNothing);
    tester.view.resetViewInsets();
    await tester.pumpAndSettle();

    await _tap(
      tester,
      find.byWidgetPredicate(
        (widget) =>
            widget is LedgerIconButton && widget.label == 'Search activity',
      ),
    );
    await tester.enterText(find.byType(EditableText), 'metro');
    await tester.pumpAndSettle();
    expect(find.text('Metro ride'), findsOneWidget);
    expect(find.text('Corner Coffee'), findsNothing);
    await _tap(tester, find.text('Metro ride'));
    expect(find.text('Entry details'), findsOneWidget);
  });

  testWidgets(
    'renders fallback and reduced motion at narrow width and large type',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 680);
      tester.view.viewPadding = const FakeViewPadding(bottom: 22, top: 20);
      tester.platformDispatcher.textScaleFactorTestValue = 1.65;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetViewPadding);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await _start(tester);
      final context = tester.element(find.byType(DashboardPage));
      ProviderScope.containerOf(context)
          .read(visualSettingsProvider.notifier)
          .configure(
            appearance: Appearance.dark,
            glass: GlassMode.off,
            reduceMotion: true,
            dynamicColor: true,
          );
      await tester.pumpAndSettle();
      final dock = tester.element(find.byType(LedgerDock));
      expect(prism.LiquidGlassScope.of(dock), isFalse);
      expect(prism.Theme.of(dock).brightness, Brightness.dark);
      expect(MediaQuery.disableAnimationsOf(dock), isTrue);
      expect(
        tester.getRect(find.byType(LedgerDock)).bottom,
        lessThanOrEqualTo(658),
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('keeps the compact dock destinations independently tappable', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 640);
    tester.platformDispatcher.textScaleFactorTestValue = 1.65;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await _start(tester, locale: const Locale('en'));
    final dock = find.byType(LedgerDock);
    for (final (label, page) in [
      ('Insights', InsightsPage),
      ('Assets', AccountsPage),
      ('Profile', ProfilePage),
      ('Ledger', DashboardPage),
    ]) {
      await _tap(tester, find.descendant(of: dock, matching: find.text(label)));
      expect(find.byType(page), findsOneWidget);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('compact dock previews drag and commits only on release', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 640);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await _start(tester, locale: const Locale('en'));
    final dock = find.byType(LedgerDock);
    Offset tab(String label) =>
        tester.getCenter(find.descendant(of: dock, matching: find.text(label)));

    final canceled = await tester.startGesture(tab('Ledger'));
    await canceled.moveTo(tab('Insights'));
    await canceled.moveTo(tab('Assets'));
    await tester.pump();
    expect(find.byType(DashboardPage), findsOneWidget);
    await canceled.cancel();
    await tester.pumpAndSettle();
    expect(find.byType(DashboardPage), findsOneWidget);

    final committed = await tester.startGesture(tab('Ledger'));
    await committed.moveTo(tab('Assets'));
    await committed.moveTo(tab('Insights'));
    await tester.pump();
    expect(find.byType(DashboardPage), findsOneWidget);
    await committed.up();
    await tester.pumpAndSettle();
    expect(find.byType(InsightsPage), findsOneWidget);
  });

  testWidgets('sheet handle cancels from its current position and dismisses', (
    tester,
  ) async {
    await _start(tester);
    await _tap(tester, find.bySemanticsLabel('记一笔'));
    final handle = find.byType(LedgerSheetHandle);
    final start = tester.getCenter(handle);

    final canceled = await tester.startGesture(start);
    await canceled.moveBy(const Offset(0, 22));
    await canceled.moveBy(const Offset(0, 28));
    await tester.pump();
    expect(tester.getCenter(handle).dy, greaterThan(start.dy + 15));
    await canceled.cancel();
    await tester.pumpAndSettle();
    expect(tester.getCenter(handle).dy, closeTo(start.dy, 1));

    final committed = await tester.startGesture(start);
    await committed.moveBy(const Offset(0, 24));
    await committed.moveBy(const Offset(0, 110));
    await tester.pump();
    final current = tester.getCenter(handle);
    await committed.up();
    await tester.pump();
    expect(tester.getCenter(handle).dy, closeTo(current.dy, 1));
    await tester.pumpAndSettle();
    expect(handle, findsNothing);
    expect(find.byType(DashboardPage), findsOneWidget);
  });

  testWidgets('opens a single-field dialog ready to type and select text', (
    tester,
  ) async {
    await _start(tester, locale: const Locale('en'));
    final context = tester.element(find.byType(DashboardPage));
    String? result;
    askLedgerText(context, 'Memo', 'Market shopping').then((value) {
      result = value;
    });
    await tester.pumpAndSettle();
    final field = find.byType(EditableText);
    expect(tester.widget<EditableText>(field).focusNode.hasFocus, isTrue);
    expect(find.text('Memo'), findsOneWidget);
    await tester.longPress(field);
    await tester.pumpAndSettle();
    expect(
      tester.widget<EditableText>(field).controller.selection.isCollapsed,
      isFalse,
    );
    await tester.enterText(field, 'Groceries');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(result, 'Groceries');
  });

  testWidgets(
    'loads the independent playground and retains the stage 00 capture probe',
    (tester) async {
      await _start(tester, location: '/playground');
      expect(find.text('玻璃实验室'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('基础采样探针'),
        180,
        scrollable: find.byType(Scrollable).first,
      );
      await _tap(tester, find.text('基础采样探针'));
      expect(find.text('Prism 玻璃验证'), findsOneWidget);
      expect(find.byType(prism.LiquidGlassHost), findsOneWidget);
      expect(find.byType(prism.LiquidGlass), findsOneWidget);
      await _tap(tester, find.text('移动采样背景'));
      expect(
        find.byWidgetPredicate(
          (widget) =>
              widget is Align && widget.alignment == const Alignment(.55, 0),
        ),
        findsOneWidget,
      );
      await _tap(tester, find.text('返回'));
      expect(find.byType(GlassPlaygroundPage), findsOneWidget);
    },
  );

  testWidgets(
    'lets Android predictive back cancel and commit on an expanded route',
    (tester) async {
      await _start(tester);
      await _tap(tester, find.text('本月预算'));
      expect(find.text('预算上限'), findsOneWidget);
      final channel = SystemChannels.backGesture;
      Future<Object?> gesture(
        String method, [
        double? progress,
        int edge = 0,
      ]) async {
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
                          'touchOffset': <Object?>[3.0, 200.0],
                        },
                ),
              ),
              null,
            );
        return channel.codec.decodeEnvelope(reply!);
      }

      expect(await gesture('startBackGesture', 0), isTrue);
      await gesture('updateBackGestureProgress', .4);
      await tester.pump();
      final title = find.text('预算上限');
      final leftPeek = tester.getCenter(title);
      await gesture('cancelBackGesture');
      await tester.pump();
      expect(tester.getCenter(title).dx, closeTo(leftPeek.dx, 1));
      await tester.pump(const Duration(milliseconds: 20));
      final beforeRegrab = tester.getCenter(title);
      expect(await gesture('startBackGesture', 0, 1), isTrue);
      await tester.pump();
      expect(tester.getCenter(title).dx, closeTo(beforeRegrab.dx, 1));
      await gesture('cancelBackGesture');
      await tester.pumpAndSettle();
      expect(title, findsOneWidget);

      final rest = tester.getCenter(title);
      expect(await gesture('startBackGesture', 0, 1), isTrue);
      await gesture('updateBackGestureProgress', .45, 1);
      await tester.pump();
      final position = tester.getCenter(title);
      expect(position.dx, lessThan(rest.dx));
      await gesture('commitBackGesture');
      await tester.pump();
      expect(tester.getCenter(find.text('预算上限')).dx, closeTo(position.dx, 1));
      await tester.pumpAndSettle();
      expect(find.byType(DashboardPage), findsOneWidget);
      expect(find.text('预算上限'), findsNothing);
    },
  );
}
