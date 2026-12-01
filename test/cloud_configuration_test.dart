import 'package:accounting/app/theme/app_theme.dart';
import 'package:accounting/design_system/components.dart';
import 'package:accounting/features/sync/domain/cloud_profile.dart';
import 'package:accounting/features/sync/presentation/cloud_configuration.dart';
import 'package:accounting/l10n/generated/app_localizations.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'switching WebDAV providers keeps credentials in the correct fields and permits plaintext',
    (tester) async {
      tester.view.physicalSize = const Size(420, 960);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      CloudProfile? result;
      final existing = CloudProfile(
        address: nutstoreEndpoint,
        user: 'synthetic-user',
        appPassword: 'Synthetic credential',
        space: 'synthetic-space',
        encrypted: true,
        recovery: 'Synthetic recovery password',
        wifiOnly: true,
        autoBackup: false,
        autoSync: false,
        attachments: false,
      );
      await tester.pumpWidget(
        ProviderScope(
          child: WidgetsApp(
            color: AppTheme.seed,
            locale: const Locale('zh'),
            localizationsDelegates: const [AppLocalizations.delegate],
            supportedLocales: AppLocalizations.supportedLocales,
            builder: (_, child) => AppTheme(child: child!),
            onGenerateRoute: (_) => PageRouteBuilder<void>(
              pageBuilder: (context, _, _) => Center(
                child: LedgerButton(
                  label: 'Open settings',
                  onPressed: () async {
                    result = await editCloudProfile(context, existing);
                  },
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      Future<void> tap(String label) async {
        final button = find.text(label).last;
        await tester.ensureVisible(button);
        await tester.pumpAndSettle();
        await tester.tap(button);
        await tester.pumpAndSettle();
      }

      Finder field(String name) => find.descendant(
        of: find.byKey(ValueKey(name)),
        matching: find.byType(EditableText),
      );

      await tap('Open settings');
      await tap('服务商 · 坚果云');
      await tap('自定义 WebDAV');
      expect(
        tester.widget<EditableText>(field('cloud-user')).controller.text,
        'synthetic-user',
      );
      expect(
        tester.widget<EditableText>(field('cloud-address')).autocorrect,
        isFalse,
      );
      final password = tester.widget<EditableText>(field('cloud-app-password'));
      expect(password.controller.text, 'Synthetic credential');
      expect(password.obscureText, isTrue);
      expect(
        tester.widget<EditableText>(field('cloud-space')).controller.text,
        'synthetic-space',
      );
      await tester.enterText(
        field('cloud-address'),
        'https://example.invalid/webdav/',
      );
      await tap('加密上传内容');
      expect(field('cloud-recovery'), findsNothing);
      await tap('确定');
      await tap('确定');
      expect(result?.endpoint.host, 'example.invalid');
      expect(result?.appPassword, 'Synthetic credential');
      expect(result?.encrypted, isFalse);
      expect(result?.recovery, isNull);
    },
  );
}
