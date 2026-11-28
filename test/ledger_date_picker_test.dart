import 'package:accounting/app/theme/app_theme.dart';
import 'package:accounting/design_system/components.dart';
import 'package:accounting/features/ledger/domain/ledger_management.dart';
import 'package:accounting/features/ledger/presentation/ledger_date_picker.dart';
import 'package:accounting/l10n/generated/app_localizations.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'leap day and a cross-month range are selected without a keyboard',
    (tester) async {
      DateRange? result;
      await _start(tester, (context) async {
        result = await pickLedgerRange(
          context,
          initial: (start: DateTime(2024, 2, 28), end: DateTime(2024, 3, 2)),
        );
      });

      await _tap(tester, find.text('选择日期'));
      expect(find.byType(EditableText), findsNothing);
      await _tap(tester, _label('2024-02-29'));
      final apply = find.widgetWithText(LedgerButton, '确定');
      expect(tester.widget<LedgerButton>(apply).onPressed, isNull);
      await _tap(tester, _label('下月'));
      await _tap(tester, _label('2024-03-02'));
      await _tap(tester, find.text('取消'));
      expect(result, isNull);

      await _tap(tester, find.text('选择日期'));
      await _tap(tester, _label('2024-02-29'));
      await _tap(tester, _label('下月'));
      await _tap(tester, _label('2024-03-02'));
      await _tap(tester, apply);
      expect(result, (start: DateTime(2024, 2, 29), end: DateTime(2024, 3, 3)));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'dark mode retains precision and supports month jumps and minute wheels',
    (tester) async {
      final initial = DateTime(2024, 2, 29, 9, 30, 41);
      DateTime? result;
      await _start(
        tester,
        (context) async => result = await pickLedgerDateTime(context, initial),
        dark: true,
      );
      await _tap(tester, find.text('选择日期'));
      await _tap(tester, find.text('确定'));
      expect(result, initial);

      await _tap(tester, find.text('选择日期'));
      await _tap(tester, find.text('2024-02'));
      await _tap(tester, _label('3 月'));
      await _tap(tester, find.text('确定').last);
      await _tap(tester, _label('2024-03-03'));
      await _tap(tester, find.textContaining('设置时间'));
      await _tap(tester, _label('分钟 31'));
      await _tap(tester, find.text('确定'));
      expect(result, DateTime(2024, 3, 3, 9, 31));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('the day-of-month picker supports selection and clearing', (
    tester,
  ) async {
    ({int? day})? result;
    await _start(
      tester,
      (context) async =>
          result = await pickLedgerDayOfMonth(context, '账单日', null),
    );
    await _tap(tester, find.text('选择日期'));
    await _tap(tester, _label('账单日 1'));
    await _tap(tester, find.text('确定'));
    expect(result, (day: 1));

    await _tap(tester, find.text('选择日期'));
    await _tap(tester, find.text('确定'));
    expect(result, (day: null));
    expect(tester.takeException(), isNull);
  });
}

Future<void> _start(
  WidgetTester tester,
  Future<void> Function(BuildContext) onOpen, {
  bool dark = false,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(320, 620);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  await tester.pumpWidget(
    ProviderScope(
      child: WidgetsApp(
        color: AppTheme.seed,
        locale: const Locale('zh'),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        pageRouteBuilder: <T>(settings, builder) => PageRouteBuilder<T>(
          settings: settings,
          pageBuilder: (context, _, _) => builder(context),
        ),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: const TextScaler.linear(1.55),
            platformBrightness: dark ? Brightness.dark : Brightness.light,
            disableAnimations: true,
          ),
          child: AppTheme(child: child!),
        ),
        home: Builder(
          builder: (context) => Center(
            child: LedgerButton(
              label: '选择日期',
              onPressed: () => onOpen(context),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Finder _label(String value) => find.byWidgetPredicate(
  (widget) => widget is Semantics && widget.properties.label == value,
);

Future<void> _tap(WidgetTester tester, Finder finder) async {
  expect(finder, findsWidgets);
  await tester.ensureVisible(finder.first);
  await tester.pumpAndSettle();
  await tester.tap(finder.first);
  await tester.pumpAndSettle();
}
