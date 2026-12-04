import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:accounting/app/bootstrap/app.dart';
import 'package:accounting/app/bootstrap/ledger_storage.dart';
import 'package:accounting/app/router/app_router.dart';
import 'package:accounting/app/theme/visual_settings.dart';
import 'package:accounting/core/database/ledger_database.dart';
import 'package:accounting/features/auto_entry/application/android_features.dart';
import 'package:accounting/features/auto_entry/data/capture_inbox.dart';
import 'package:accounting/features/auto_entry/domain/receipt_text.dart';
import 'package:accounting/features/ledger/data/drift_ledger_repository.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import '../test/support/ledger_fixture.dart';
import 'support/device_screen.dart';
import 'support/qa_screenshot.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'native offline Chinese OCR goes through review before writing a ledger entry',
    (tester) async {
      final parent = await androidLedgerDirectory();
      final temp = await parent.createTemp('phase09-test-');
      final db = LedgerDatabase.open(
        File.fromUri(temp.uri.resolve('ledger.sqlite')),
      );
      try {
        final fixture = await LedgerFixture.create(db);
        await fixture.repo.activateBook(fixture.book.id);
        final bytes = await _syntheticReceipt();
        final result = await androidFeatureChannel
            .invokeMapMethod<String, Object?>('ocr', bytes);
        final match = parseReceiptImage(
          fingerprint: result!['fingerprint'] as String,
          text: result['text'] as String,
          seenAt: DateTime(2026, 12, 1, 12, 10),
        ).single;
        final candidate = match.candidate;
        expect(
          (result['text'] as String).replaceAll(RegExp(r'\s'), ''),
          contains('合计'),
        );
        expect(candidate.minor, 2980);
        expect(candidate.occurredAt, DateTime(2026, 12, 1, 10, 32));
        final inbox = CaptureInbox(db);
        await inbox.stageReceipts(
          [match, match],
          image: bytes,
          imageKey: candidate.fingerprint,
        );
        final surface = GlobalKey();
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              ledgerDatabaseProvider.overrideWithValue(db),
              initialLocationProvider.overrideWithValue('/capture'),
              deviceAppearanceProvider.overrideWith(
                (ref) async => (accent: null, lowMemory: true),
              ),
            ],
            child: RepaintBoundary(
              key: surface,
              child: const AccountingApp(locale: Locale('zh')),
            ),
          ),
        );
        final screen = DeviceScreen(tester);
        await screen.tap(find.textContaining('29.80'));
        await screen.tap(find.text('核对识别结果'));
        expect(await fixture.repo.list(fixture.book.id), isEmpty);
        expect((await inbox.list()).single.candidate, candidate);
        await qaScreenshot(
          tester,
          surface,
          parent,
          'phase09-review.png',
          enabled: const bool.fromEnvironment('CAPTURE_ANDROID_FEATURES'),
        );
        await screen.tap(find.text('选择账户'));
        await screen.tap(find.text('${fixture.cash.name} · CNY'));
        await screen.tap(find.text('保存账单'));
        await screen.see(find.text('暂无待确认账单。'));
        final row = (await fixture.repo.list(fixture.book.id)).single;
        final saved = (await fixture.repo.find(row.cursor.id))!;
        expect(saved.plan.postings.first.minor, -2980);
        expect(saved.source, (
          type: captureSourceType,
          key: candidate.fingerprint,
        ));
        expect(await fixture.repo.checkIntegrity(), isEmpty);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        await db.close();
        await temp.delete(recursive: true);
      }
    },
  );
}

Future<Uint8List> _syntheticReceipt() async {
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder);
  canvas.drawColor(const ui.Color(0xffffffff), ui.BlendMode.src);
  final lines = ['测试小票', '商品 16.50', '合计 29.80', '2026-12-01 10:32'];
  for (final (index, line) in lines.indexed) {
    final builder =
        ui.ParagraphBuilder(
            ui.ParagraphStyle(fontSize: 66, locale: const Locale('zh')),
          )
          ..pushStyle(
            ui.TextStyle(
              color: const ui.Color(0xff000000),
              fontFamily: index == 3 ? 'monospace' : null,
              fontSize: index == 3 ? 76 : null,
              fontWeight: index == 3 ? ui.FontWeight.w400 : ui.FontWeight.w600,
            ),
          )
          ..addText(line);
    final paragraph = builder.build()
      ..layout(const ui.ParagraphConstraints(width: 1000));
    canvas.drawParagraph(paragraph, ui.Offset(65, 53 + index * 125.0));
  }
  final picture = recorder.endRecording();
  final image = await picture.toImage(1100, 640);
  try {
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    return bytes!.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes);
  } finally {
    image.dispose();
    picture.dispose();
  }
}
