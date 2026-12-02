import 'package:accounting/app/theme/app_theme.dart';
import 'package:accounting/design_system/ledger_dialog.dart';
import 'package:accounting/features/ledger/presentation/ledger_format.dart';
import 'package:accounting/features/security/application/privacy_controller.dart';
import 'package:accounting/features/security/presentation/privacy_gate.dart';
import 'package:accounting/l10n/generated/app_localizations.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/ledger_fixture.dart';

void main() {
  testWidgets(
    'lock gates content and a background transition requires authentication again',
    (tester) async {
      final platform =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      platform.setMockMethodCallHandler(securityChannel, (call) async {
        if (call.method == 'state') {
          return {
            'enabled': true,
            'hidden': true,
            'secure': false,
            'biometric': false,
            'automatic': false,
            'biometricAvailable': false,
          };
        }
        if (call.method == 'verify') {
          return call.arguments['current'] == 'synthetic' ? 1 : 0;
        }
        return null;
      });
      addTearDown(
        () => platform.setMockMethodCallHandler(securityChannel, null),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [nativePrivacyProvider.overrideWithValue(true)],
          child: WidgetsApp(
            color: AppTheme.seed,
            locale: const Locale('zh'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: const [AppLocalizations.delegate],
            builder: (_, _) =>
                const AppTheme(child: PrivacyGate(child: _SyntheticLedger())),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('应用已锁定'), findsOneWidget);
      expect(find.text('QA ledger'), findsNothing);
      expect(
        tester.widget<EditableText>(find.byType(EditableText)).obscureText,
        isTrue,
      );

      await tester.enterText(find.byType(EditableText), 'fake');
      await tester.tap(find.text('解锁'));
      await tester.pumpAndSettle();
      expect(find.text('密码错误。'), findsOneWidget);
      expect(find.text('QA ledger'), findsNothing);

      await tester.enterText(find.byType(EditableText), 'synthetic');
      await tester.tap(find.text('解锁'));
      await tester.pumpAndSettle();
      expect(find.text('应用已锁定'), findsNothing);
      expect(find.text('QA ledger'), findsOneWidget);
      expect(find.text('••••'), findsOneWidget);
      expect(find.text('¥12.00'), findsNothing);

      final scope = ProviderScope.containerOf(
        tester.element(find.byType(PrivacyGate)),
      );
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      expect(scope.read(privacyControllerProvider).requireValue.locked, isTrue);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('应用已锁定'), findsOneWidget);
      expect(find.text('QA ledger'), findsNothing);

      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 480);
      tester.view.viewInsets = const FakeViewPadding(bottom: 280);
      addTearDown(tester.view.reset);
      await tester.pumpAndSettle();
      final unlock = find.text('解锁');
      await tester.ensureVisible(unlock);
      await tester.pumpAndSettle();
      expect(tester.getBottomLeft(unlock).dy, lessThan(200));
    },
  );

  testWidgets('changing separate privacy controls keeps both changes', (
    tester,
  ) async {
    final platform =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final settings = {'hidden': false, 'secure': false};
    platform.setMockMethodCallHandler(securityChannel, (call) async {
      if (call.method == 'privacy') {
        settings.addAll(Map<String, bool>.from(call.arguments as Map));
      }
      return call.method == 'state' ? {...settings} : null;
    });
    addTearDown(() => platform.setMockMethodCallHandler(securityChannel, null));
    final scope = ProviderContainer.test(
      overrides: [nativePrivacyProvider.overrideWithValue(true)],
    );
    await scope.read(privacyControllerProvider.future);
    final policy = scope.read(privacyControllerProvider.notifier);
    await Future.wait([
      policy.configure(hidden: true),
      policy.configure(secure: true),
    ]);
    final current = scope.read(privacyControllerProvider).requireValue;
    expect(current.hidden, isTrue);
    expect(current.secure, isTrue);
  });
}

class _SyntheticLedger extends StatelessWidget {
  const _SyntheticLedger();

  @override
  Widget build(BuildContext context) => Column(
    children: [
      const Text('QA ledger'),
      Text(
        visibleLedgerMoney(context, LedgerFixture.cny, BigInt.from(1200), 'zh'),
      ),
      LedgerTextField(
        label: 'QA amount',
        initial: '12.00',
        sensitiveAmount: true,
        onChanged: (_) {},
      ),
    ],
  );
}
