import 'dart:async';

import 'package:accounting/app/theme/app_theme.dart';
import 'package:accounting/design_system/components.dart';
import 'package:accounting/features/sync/application/cloud_settings.dart';
import 'package:accounting/features/sync/data/dav_client.dart';
import 'package:accounting/features/sync/domain/cloud_profile.dart';
import 'package:accounting/features/sync/presentation/cloud_configuration.dart';
import 'package:accounting/l10n/generated/app_localizations.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

void main() {
  testWidgets(
    'isolates probe and save, guards dirty back, and saves plaintext only after confirmation',
    (tester) async {
      tester.view.physicalSize = const Size(360, 740);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final existing = CloudProfile(
        address: nutstoreEndpoint,
        user: 'synthetic-user',
        appPassword: 'Synthetic credential',
        space: 'synthetic-space',
        encrypted: true,
        recovery: 'Synthetic recovery password',
        wifiOnly: true,
        autoBackup: true,
        autoSync: false,
        attachments: true,
      );
      final settings = _Settings(existing);
      var probes = 0;
      final response = Completer<DavCapabilities>();
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (context, _) => Center(
              child: LedgerButton(
                label: 'Open settings',
                onPressed: () => context.push('/connection'),
              ),
            ),
            routes: [
              GoRoute(
                path: 'connection',
                builder: (_, _) => const CloudConfigurationPage(),
              ),
            ],
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            cloudSettingsProvider.overrideWith(() => settings),
            cloudProbeProvider.overrideWithValue((_) {
              probes++;
              return response.future;
            }),
          ],
          child: WidgetsApp.router(
            color: AppTheme.seed,
            locale: const Locale('zh'),
            localizationsDelegates: const [AppLocalizations.delegate],
            supportedLocales: AppLocalizations.supportedLocales,
            builder: (_, child) => AppTheme(child: child!),
            routerConfig: router,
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
      final footer = find.text('保存配置');
      final initialFooter = tester.getCenter(footer);
      await tap('服务商');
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
      await tester.tap(find.bySemanticsLabel('显示密码').first);
      await tester.pumpAndSettle();
      expect(
        tester.widget<EditableText>(field('cloud-app-password')).obscureText,
        isFalse,
      );

      await tester.enterText(field('cloud-address'), 'http://example.invalid/');
      await tap('保存配置');
      expect(find.textContaining('完整 HTTPS 地址'), findsWidgets);
      expect(settings.saves, 0);
      await tester.enterText(
        field('cloud-address'),
        'https://example.invalid/dav/',
      );
      await tap('测试读写权限');
      expect(find.text('正在测试连接…'), findsOneWidget);
      await tap('测试读写权限');
      await tap('保存配置');
      expect(probes, 1);
      expect(settings.saves, 0);
      response.completeError(const DavFailure(DavProblem.authorization));
      await tester.pumpAndSettle();
      expect(find.textContaining('授权失败'), findsOneWidget);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tap('取消');
      expect(footer, findsOneWidget);
      await tap('生成独立恢复密钥');
      await tap('生成独立恢复密钥');
      final generated = tester.widget<EditableText>(field('cloud-recovery'));
      expect(generated.obscureText, isTrue);
      expect(generated.controller.text != existing.recovery, isTrue);
      expect(find.text('复制恢复密钥'), findsOneWidget);
      await tap('加密上传内容');
      expect(field('cloud-recovery'), findsNothing);
      expect(tester.getCenter(footer), initialFooter);
      await tap('保存配置');
      await tap('取消');
      expect(settings.saves, 0);
      await tap('保存配置');
      await tap('保存配置');
      expect(find.text('Open settings'), findsOneWidget);
      final result = settings.saved!;
      expect(result.endpoint.host, 'example.invalid');
      expect(result.appPassword, 'Synthetic credential');
      expect(result.encrypted, isFalse);
      expect(result.recovery, isNull);
      expect(result.autoBackup, isTrue);
      expect(result.attachments, isTrue);
    },
  );
}

class _Settings extends CloudSettings {
  _Settings(this.initial);

  final CloudProfile initial;
  CloudProfile? saved;
  int saves = 0;

  @override
  Future<CloudProfile?> build() async => initial;

  @override
  Future<void> save(CloudProfile? profile) async {
    saves++;
    saved = profile;
    state = AsyncData(profile);
  }
}
