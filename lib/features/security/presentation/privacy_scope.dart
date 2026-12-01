import 'package:flutter/widgets.dart';

class AmountPrivacy extends InheritedWidget {
  const AmountPrivacy({super.key, required this.hidden, required super.child});
  final bool hidden;

  static bool hides(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AmountPrivacy>()?.hidden ??
      false;

  @override
  bool updateShouldNotify(AmountPrivacy oldWidget) =>
      oldWidget.hidden != hidden;
}
