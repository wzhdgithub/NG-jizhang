import 'package:accounting/app/bootstrap/app.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

void main() {
  testWidgets('opens and returns from the Prism render check in Chinese', (
    tester,
  ) async {
    await tester.pumpWidget(
      const ProviderScope(child: AccountingApp(locale: Locale('zh'))),
    );
    await tester.pumpAndSettle();
    expect(find.text('记账（开发版）'), findsOneWidget);

    await tester.tap(find.text('验证 Prism 玻璃'));
    await tester.pumpAndSettle();
    expect(find.text('Prism 玻璃验证'), findsOneWidget);
    expect(find.byType(prism.LiquidGlassHost), findsOneWidget);
    expect(find.byType(prism.LiquidGlass), findsOneWidget);

    await tester.tap(find.text('移动采样背景'));
    await tester.pumpAndSettle();
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is Align && widget.alignment == const Alignment(0.55, 0),
      ),
      findsOneWidget,
    );

    await tester.tap(find.text('返回'));
    await tester.pumpAndSettle();
    expect(find.text('阶段 00 · 环境验证'), findsOneWidget);
  });

  testWidgets('loads the English localization', (tester) async {
    await tester.pumpWidget(
      const ProviderScope(child: AccountingApp(locale: Locale('en'))),
    );
    await tester.pumpAndSettle();
    expect(find.text('Accounting (Development)'), findsOneWidget);
    expect(find.text('Check Prism glass'), findsOneWidget);
  });
}
