import 'dart:io';

import 'package:accounting/app/bootstrap/app.dart';
import 'package:accounting/app/bootstrap/ledger_storage.dart';
import 'package:accounting/app/router/app_router.dart';
import 'package:accounting/app/theme/visual_settings.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'support/device_screen.dart';
import 'support/qa_screenshot.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  const reopening = bool.fromEnvironment('SETTINGS_REOPEN');
  const sandbox = 'dev.localfinance.accounting.settingsqa';
  final saved = decodeVisualSettings('''
    {"appearance":"dark","glass":"off","dynamicColor":false,"reduceMotion":true,
     "haptics":false,"color":4281558627,"language":"english",
     "accounts":{"synthetic-book":"synthetic-wallet"}}
  ''');
  testWidgets(
    reopening
        ? 'recovers the actual device preferences after a new process starts'
        : 'persists actual Android preferences and displays packager and OCR notices',
    (tester) async {
      final directory = await androidLedgerDirectory();
      expect(directory.path.split(Platform.pathSeparator), contains(sandbox));
      if (!reopening) await saveVisualSettings(saved);
      final actual = await loadVisualSettings();
      expect(actual.appearance, saved.appearance);
      expect(actual.glass, saved.glass);
      expect(actual.reduceMotion, saved.reduceMotion);
      expect(actual.haptics, saved.haptics);
      expect(actual.color, saved.color);
      expect(actual.language, saved.language);
      expect(actual.accounts, saved.accounts);
      if (reopening) {
        await saveVisualSettings(defaultVisualSettings);
        return;
      }
      final root = GlobalKey();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            initialVisualSettingsProvider.overrideWithValue(actual),
            initialLocationProvider.overrideWithValue('/about'),
          ],
          child: RepaintBoundary(key: root, child: const AccountingApp()),
        ),
      );
      final screen = DeviceScreen(tester);
      await screen.see(find.text('About'));
      await screen.see(find.textContaining(RegExp(r'^\d+\.\d+\.\d+$')));
      await screen.tap(find.text('App details'));
      await screen.see(find.text(sandbox));
      await qaScreenshot(
        tester,
        root,
        directory,
        'phase11-about.png',
        enabled: const bool.fromEnvironment('CAPTURE_RELEASE_SETTINGS'),
      );
      await screen.tap(find.text('Open-source licenses'));
      final ocr = find.text('PaddleOCR and PP-OCRv6');
      await tester.scrollUntilVisible(
        ocr,
        160,
        scrollable: find.byType(Scrollable).last,
      );
      await screen.tap(ocr);
      await screen.see(find.textContaining('Apache License'));
    },
  );
}
