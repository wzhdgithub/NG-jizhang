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
