import 'dart:convert';

import 'package:accounting/features/updates/domain/update_manifest.dart';
import 'package:accounting/features/updates/infrastructure/android_update.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('the updater selects a package using the device ABI order', (
    tester,
  ) async {
    const expectedAbi = String.fromEnvironment('ACCOUNTING_TEST_ABI');
    expect(expectedAbi, isNotEmpty);
    final identity = await const AndroidUpdate().identity();
    expect(identity.supportedAbis.first, expectedAbi);

    final update = UpdateManifest.decode(
      utf8.encode(
        jsonEncode({
          'schemaVersion': 1,
          'channel': 'stable',
          'packageName': identity.package,
          'versionName': '0.1.4',
          'versionCode': 5,
          'publishedAt': '2026-12-05T00:00:00Z',
          'releaseNotes': 'Synthetic ABI selection scenario',
          'apkUrl': 'https://example.invalid/universal.apk',
          'fallbackApkUrls': <String>[],
          'apkBytes': 1024,
          'sha256': 'a' * 64,
          'minimumAndroidApi': 24,
          'minimumSupportedVersionCode': 1,
          'apkVariants': {
            expectedAbi: {
              'apkUrl': 'https://example.invalid/$expectedAbi.apk',
              'fallbackApkUrls': <String>[],
              'apkBytes': 512,
              'sha256': 'b' * 64,
            },
          },
        }),
      ),
      supportedAbis: identity.supportedAbis,
    );
    expect(update.urls.single.path, '/$expectedAbi.apk');
    expect(update.bytes, 512);
    expect(update.sha256, 'b' * 64);
  });
}
