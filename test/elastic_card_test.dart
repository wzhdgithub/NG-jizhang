import 'package:accounting/design_system/elastic_card.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

const _card = ValueKey('card');
const _sibling = ValueKey('sibling');
const _content = ValueKey('content');

void main() {
  testWidgets('drag reverses continuously and a new press takes over rebound', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 840));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      _fixture(holdToDrag: const Duration(milliseconds: 260)),
    );
    final content = find.byKey(_content);
    final origin = tester.getCenter(content);
    final sibling = tester.getTopLeft(find.byKey(_sibling));
    final size = tester.getSize(content);

    final gesture = await tester.startGesture(origin);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    expect(tester.getRect(content).width, lessThan(size.width));
    await tester.pump(const Duration(milliseconds: 160));
    // Holding first makes even a vertical-dominant drag available to the card.
    await gesture.moveBy(const Offset(95, 130));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 72));
    final held = tester.getCenter(content);
    expect(held.dx - origin.dx, inInclusiveRange(3, 12));
    expect(held.dy - origin.dy, inInclusiveRange(2, 9));
    expect(tester.getTopLeft(find.byKey(_sibling)), sibling);
    expect(tester.getSize(content), size);

    await gesture.moveTo(origin - const Offset(130, 100));
    await tester.pump();
    expect(tester.getCenter(content), held);
    await tester.pump(const Duration(milliseconds: 90));
    expect(tester.getCenter(content).dx, lessThan(origin.dx - 3));
    expect(tester.getCenter(content).dy, lessThan(origin.dy - 2));

    await gesture.up();
    await tester.pump(const Duration(milliseconds: 45));
    final rebounding = tester.getCenter(content);
    final next = await tester.startGesture(origin);
    await tester.pump();
    expect(tester.getCenter(content), rebounding);
    await next.moveBy(const Offset(100, -20));
    await tester.pump(const Duration(milliseconds: 80));
    expect(tester.getCenter(content).dx, greaterThan(origin.dx + 3));
    await next.cancel();
    await tester.pumpAndSettle();
    expect(tester.getCenter(content), origin);
    expect(tester.getTopLeft(find.byKey(_sibling)), sibling);
  });

  testWidgets(
    'horizontal drag, vertical scroll, tap and long press arbitrate',
    (tester) async {
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      var taps = 0;
      var holds = 0;
      await tester.pumpWidget(
        _fixture(scroll: scroll, onTap: () => taps++, onHold: () => holds++),
      );
      final content = find.byKey(_content);
      final home = tester.getCenter(content);
      await tester.tapAt(home);
      await tester.pumpAndSettle();
      expect(taps, 1);

      final drag = await tester.startGesture(home);
      await drag.moveBy(const Offset(90, 5));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 90));
      expect(tester.getCenter(content).dx, greaterThan(home.dx + 3));
      await drag.moveBy(const Offset(-160, 75));
      await tester.pumpAndSettle();
      expect(tester.getCenter(content).dx, lessThan(home.dx - 3));
      await drag.up();
      await tester.pumpAndSettle();
      expect(taps, 1);
      expect(scroll.offset, 0);

      await tester.longPressAt(home);
      await tester.pumpAndSettle();
      expect(holds, 1);
      expect(taps, 1);

      await tester.dragFrom(home, const Offset(0, -125));
      await tester.pumpAndSettle();
      expect(scroll.offset, greaterThan(50));
      expect(taps, 1);
    },
  );

  testWidgets('reduced motion, background and inactive branch reset the pose', (
    tester,
  ) async {
    await tester.pumpWidget(_fixture(reduced: true));
    final content = find.byKey(_content);
    final home = tester.getRect(content);
    var gesture = await tester.startGesture(home.center);
    await gesture.moveBy(const Offset(120, 0));
    await tester.pumpAndSettle();
    expect(tester.getRect(content), home);
    await gesture.up();

    await tester.pumpWidget(_fixture());
    gesture = await tester.startGesture(home.center);
    await gesture.moveBy(const Offset(100, 5));
    await tester.pumpAndSettle();
    expect(tester.getRect(content), isNot(home));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(tester.getRect(content), home);
    await gesture.cancel();

    gesture = await tester.startGesture(home.center);
    await gesture.moveBy(const Offset(-100, 5));
    await tester.pumpAndSettle();
    expect(tester.getRect(content), isNot(home));
    await tester.pumpWidget(_fixture(active: false));
    expect(tester.getRect(content), home);
    await tester.pumpWidget(_fixture());
    await gesture.cancel();
    expect(tester.getRect(content), home);
  });

  testWidgets('a root modal resets a card in a nested navigator', (
    tester,
  ) async {
    final root = GlobalKey<NavigatorState>();
    await tester.pumpWidget(_fixture(root: root));
    final content = find.byKey(_content);
    final home = tester.getCenter(content);
    final drag = await tester.startGesture(home);
    await drag.moveBy(const Offset(120, 0));
    await tester.pumpAndSettle();
    expect(tester.getCenter(content).dx, greaterThan(home.dx + 3));

    root.currentState!.push<void>(
      PageRouteBuilder(
        opaque: false,
        pageBuilder: (_, _, _) => const SizedBox.expand(),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.getCenter(content), home);
    root.currentState!.pop();
    await tester.pumpAndSettle();
    await drag.cancel();
    expect(tester.getCenter(content), home);
  });
}

Widget _fixture({
  ScrollController? scroll,
  VoidCallback? onTap,
  VoidCallback? onHold,
  Duration? holdToDrag,
  GlobalKey<NavigatorState>? root,
  bool reduced = false,
  bool active = true,
}) {
  final page = Builder(
    builder: (context) => MediaQuery(
      data: MediaQuery.of(context).copyWith(disableAnimations: reduced),
      child: TickerMode(
        enabled: active,
        child: ListView(
          controller: scroll,
          padding: const EdgeInsets.all(24),
          children: [
            ElasticCard(
              key: _card,
              radius: BorderRadius.circular(20),
              color: const Color(0xFFDEFAE3),
              holdToDrag: holdToDrag,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onTap,
                onLongPress: onHold,
                child: const SizedBox(key: _content, height: 132),
              ),
            ),
            const SizedBox(key: _sibling, height: 1000),
          ],
        ),
      ),
    ),
  );
  return WidgetsApp(
    navigatorKey: root,
    color: const Color(0xFFDEFAE3),
    pageRouteBuilder: <T>(settings, builder) => PageRouteBuilder<T>(
      settings: settings,
      pageBuilder: (context, _, _) => builder(context),
    ),
    home: root == null
        ? page
        : Navigator(
            onGenerateRoute: (_) =>
                PageRouteBuilder<void>(pageBuilder: (_, _, _) => page),
          ),
  );
}
