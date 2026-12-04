import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:accounting/app/bootstrap/app.dart';
import 'package:accounting/app/bootstrap/ledger_storage.dart';
import 'package:accounting/app/router/app_router.dart';
import 'package:accounting/core/database/ledger_database.dart';
import 'package:accounting/features/backup/application/backup_actions.dart';
import 'package:accounting/features/security/application/privacy_controller.dart';
import 'package:accounting/features/sync/application/cloud_tasks.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import '../test/support/dav_fixture.dart';
import 'support/device_screen.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'cloud settings exercise a loopback TLS server and isolated ledger',
    (tester) async {
      final directory = await androidLedgerDirectory();
      expect(
        directory.path.split(Platform.pathSeparator),
        contains('dev.localfinance.accounting.settingsqa'),
      );
      final previous = await loadCloudProfile(securityChannel);
      final temporary = await directory.createTemp('cloud-settings-');
      final db = LedgerDatabase.open(
        File.fromUri(temporary.uri.resolve('ledger.sqlite')),
      );
      final fixture = await DavFixture.bindWithCertificate(
        base64Decode(const String.fromEnvironment('SETTINGS_TEST_CERT')),
        base64Decode(const String.fromEnvironment('SETTINGS_TEST_KEY')),
      );
      final overrides = HttpOverrides.current;
      HttpOverrides.global = _TrustedFixture(fixture.trust);
      final screen = DeviceScreen(tester);
      const recovery = 'Synthetic Test Recovery';

      try {
        await writeCloudProfile(securityChannel, null);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              initialLocationProvider.overrideWithValue('/webdav'),
              ledgerDatabaseProvider.overrideWithValue(db),
              privateDataDirectoryProvider.overrideWith((_) async => temporary),
            ],
            child: const AccountingApp(locale: Locale('zh')),
          ),
        );

        await screen.see(find.text('尚未配置'));
        await screen.tap(find.text('连接设置'));
        await screen.tap(find.text('服务商'));
        await screen.tap(find.text('自定义 WebDAV'));
        Future<void> enter(String key, String value) async {
          final field = find.descendant(
            of: find.byKey(ValueKey(key)),
            matching: find.byType(EditableText),
          );
          await screen.see(field);
          await tester.ensureVisible(field);
          await tester.enterText(field, value);
          await tester.pumpAndSettle();
        }

        await enter('cloud-address', fixture.profile().endpoint.toString());
        await enter('cloud-user', 'qa');
        await enter('cloud-app-password', 'synthetic');
        await enter('cloud-recovery', recovery);
        await screen.tap(find.text('生成独立恢复密钥'));
        await screen.tap(find.text('取消'));
        await screen.tap(find.text('保存配置'));
        await screen.see(find.text('连接配置已保存。'));
        expect((await loadCloudProfile(securityChannel))?.encrypted, isTrue);

        await screen.tap(find.text('仅在 Wi-Fi 下运行'));
        await screen.tap(find.text('测试读写权限'));
        await screen.see(find.text('已连接'));
        expect(fixture.calls, greaterThan(0));
        expect(
          fixture.files.keys.where((name) => name.contains('/probe-')),
          isEmpty,
        );

        await screen.tap(find.text('立即备份到云端'));
        await screen.see(
          find.text('云备份已上传并校验。'),
          timeout: const Duration(seconds: 30),
        );
        expect(
          fixture.files.keys.where((name) => name.endsWith('.afb')),
          hasLength(1),
        );
        await screen.tap(find.text('恢复完整备份'));
        await screen.tap(find.textContaining('· 加密备份').last);
        final recoveryInput = find.byType(EditableText);
        await screen.see(recoveryInput);
        await tester.enterText(recoveryInput, recovery);
        await screen.tap(find.text('确定'));
        await screen.tap(find.text('恢复完整备份').last);
        await screen.see(
          find.text('备份已恢复。'),
          timeout: const Duration(seconds: 30),
        );

        final release = Completer<void>();
        fixture.pauseRequests = release.future;
        await screen.tap(find.text('立即同步账单'));
        await screen.see(find.text('正在双向同步账单…'));
        fixture.pauseRequests = null;
        release.complete();
        await screen.see(find.textContaining('本轮同步完成'));

        fixture.reject = true;
        await screen.tap(find.text('测试读写权限'));
        await screen.see(find.text('连接失败'));
        await screen.see(find.text('授权失败，请检查账号及应用密码。'));
        fixture.reject = false;
        await screen.tap(find.text('重试'));
        await screen.see(find.text('已连接'));

        await fixture.server.close(force: true);
        await screen.tap(find.text('测试读写权限'));
        await screen.see(find.text('网络中断或服务未响应。'));
        await screen.tap(find.text('断开 WebDAV'));
        await screen.tap(find.text('断开 WebDAV').last);
        await screen.see(find.text('尚未配置'));
        expect(await loadCloudProfile(securityChannel), isNull);
        expect(tester.takeException(), isNull);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        HttpOverrides.global = overrides;
        await writeCloudProfile(securityChannel, previous);
        await fixture.close();
        await db.close();
        await temporary.delete(recursive: true);
      }
    },
  );
}

class _TrustedFixture(this.trust) extends HttpOverrides {
  final SecurityContext trust;

  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      super.createHttpClient(context ?? trust);
}
