import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

Finder labeled(String label) => find.byWidgetPredicate(
  (widget) => widget is Semantics && widget.properties.label == label,
);

final class DeviceScreen {
  DeviceScreen(this.tester);
  final WidgetTester tester;

  Finder get expression => find.byKey(const ValueKey('entry-expression'));
  String? get amount => tester.widget<Text>(expression).data;

  Future<void> see(
    Finder match, {
    Duration timeout = const Duration(seconds: 8),
  }) async {
    final deadline = Stopwatch()..start();
    while (match.evaluate().isEmpty && deadline.elapsed < timeout) {
      await tester.pump(const Duration(milliseconds: 60));
      await Future<void>.delayed(const Duration(milliseconds: 35));
    }
    expect(
      match,
      findsWidgets,
      reason: find
          .byType(Text)
          .evaluate()
          .map((element) => (element.widget as Text).data)
          .whereType<String>()
          .take(35)
          .join(' | '),
    );
  }

  Future<void> tap(Finder match) async {
    await see(match);
    final visible = match.hitTestable();
    for (var attempt = 0; attempt < 3; attempt++) {
      await tester.ensureVisible(match.first);
      await tester.pumpAndSettle();
      if (visible.evaluate().isNotEmpty) break;
      await tester.pump(const Duration(milliseconds: 180));
    }
    expect(visible, findsWidgets);
    await tester.tap(visible.first);
    await tester.pumpAndSettle();
  }

  Future<void> typeAmount(String amount) async {
    await see(expression);
    for (final digit in amount.split('')) {
      await tap(find.text(digit));
    }
  }
}
