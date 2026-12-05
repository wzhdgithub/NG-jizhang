import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:accounting/app/bootstrap/app.dart';
import 'package:accounting/app/bootstrap/ledger_storage.dart';
import 'package:accounting/app/router/app_router.dart';
import 'package:accounting/core/database/ledger_database.dart';
import 'package:accounting/features/desktop_widgets/application/widget_data.dart';
import 'package:accounting/features/ledger/domain/ledger.dart';
import 'package:accounting/features/ledger/domain/ledger_management.dart';
import 'package:accounting/features/ledger/data/drift_ledger_repository.dart';
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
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
    'Android applies the shared preview for every provider, size and theme',
    (tester) async {
      final db = LedgerDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final fixture = await LedgerFixture.create(db);
      final now = DateTime(2026, 12, 19, 12);
      final parent = const bool.fromEnvironment('WIDGET_SCREENSHOTS')
          ? await Directory.fromUri(
              (await androidLedgerDirectory()).uri.resolve('widget-render/'),
            ).create(recursive: true)
          : null;
      await fixture.post(
        CashFlow.income(LedgerFixture.amount(fixture.cash, 450000), [
          LedgerFixture.split(fixture.salary, 450000),
        ]),
        occurredAt: now.subtract(const Duration(days: 7)),
      );
      await fixture.post(fixture.expense(8650), occurredAt: now);
      for (final (offset, amount) in [
        (1, 18400),
        (2, 3490),
        (3, 9500),
        (5, 26430),
        (8, 1420),
        (11, 29840),
        (14, 2750),
      ]) {
        await fixture.post(
          CashFlow.expense(LedgerFixture.amount(fixture.cash, amount), [
            LedgerFixture.split(
              offset.isEven ? fixture.travel : fixture.food,
              amount,
            ),
          ]),
          occurredAt: now.subtract(Duration(days: offset)),
        );
      }
      await fixture.repo.saveBudget(
        bookId: fixture.book.id,
        categoryId: null,
        range: calendarMonth(now),
        minor: 400000,
        monthly: true,
        rollover: false,
      );
      const language = String.fromEnvironment(
        'WIDGET_QA_LANGUAGE',
        defaultValue: 'en',
      );
      final snapshots = await WidgetData(db, fixture.repo, now, language).batch(
        {
          for (final kind in widgetKinds)
            kind: {
              'kind': kind,
              'book': fixture.book.id,
              if (kind == 'goal') ...{
                'wallet': fixture.cash.id,
                'target': '500000',
              },
            },
        },
      );

      for (final kind in widgetKinds) {
        for (final theme in [
          'dynamic',
          'plain',
          'dark',
          'soft',
          'glass',
          'image',
        ]) {
          for (final (width, height) in [
            if (kind == 'tools' || kind == 'quick' || kind == 'capture') ...[
              (300, 72),
              (180, 150),
            ] else if (kind == 'recent') ...[
              (300, 152),
              (300, 306),
            ] else ...[
              (158, 152),
              (300, 152),
            ],
          ]) {
            final png = await widgetChannel.invokeMethod<Uint8List>('preview', {
              'kind': kind,
              'width': width,
              'height': height,
              'language': language,
              'config': jsonEncode({'kind': kind, 'theme': theme}),
              'data': jsonEncode(snapshots[kind]),
            });
            expect(png, isNotNull, reason: '$kind/$theme/$width/$height');
            final codec = await ui.instantiateImageCodec(png!);
            final frame = await codec.getNextFrame();
            expect(
              frame.image.width / frame.image.height,
              closeTo(width / height, .025),
            );
            final rgba = (await frame.image.toByteData())!.buffer.asUint8List();
            final center =
                ((frame.image.height ~/ 2) * frame.image.width +
                    frame.image.width ~/ 2) *
                4;
            expect(
              rgba[center + 3],
              greaterThan(160),
              reason: '$kind/$theme/$width/$height',
            );
            if (parent != null) {
              await File.fromUri(
                parent.uri.resolve('$kind-$width-$height-$theme.png'),
              ).writeAsBytes(png);
            }
            frame.image.dispose();
            codec.dispose();
          }
        }
      }
      final png = await widgetChannel.invokeMethod<Uint8List>('preview', {
        'kind': 'today',
        'width': 158,
        'height': 152,
        'config': '{"kind":"today","hidden":true}',
        'data': jsonEncode(snapshots['today']),
      });
      final hiddenAgain = await widgetChannel.invokeMethod<Uint8List>(
        'preview',
        {
          'kind': 'today',
          'width': 158,
          'height': 152,
          'config': '{"kind":"today","hidden":true}',
          'data': '{}',
        },
      );
      expect(png, orderedEquals(hiddenAgain!));
    },
    timeout: const Timeout(Duration(minutes: 4)),
  );

  testWidgets('gallery opens a dedicated editor and independent instance tab', (
    tester,
  ) async {
    final directory = await androidLedgerDirectory();
    final database = LedgerDatabase(NativeDatabase.memory());
    final fixture = await LedgerFixture.create(database);
    final now = DateTime.now();
    await fixture.post(fixture.expense(8650), occurredAt: now);
    await fixture.repo.saveBudget(
      bookId: fixture.book.id,
      categoryId: null,
      range: calendarMonth(now),
      minor: 400000,
      monthly: true,
      rollover: false,
    );
    final surface = GlobalKey();
    final device = DeviceScreen(tester);
    Future<void> capture(String name, {int expectedImages = 0}) async {
      const screenshots = bool.fromEnvironment('WIDGET_SCREENSHOTS');
      if (!screenshots) return;
      final deadline = Stopwatch()..start();
      while (find.byType(Image).evaluate().length < expectedImages &&
          deadline.elapsed < const Duration(seconds: 12)) {
        await tester.pump(const Duration(milliseconds: 90));
        await Future<void>.delayed(const Duration(milliseconds: 45));
      }
      expect(
        find.byType(Image).evaluate().length,
        greaterThanOrEqualTo(expectedImages),
      );
      await qaScreenshot(
        tester,
        surface,
        directory,
        'widget-$name.png',
        enabled: true,
      );
    }

    try {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ledgerDatabaseProvider.overrideWithValue(database),
            initialLocationProvider.overrideWithValue('/widgets'),
          ],
          child: RepaintBoundary(
            key: surface,
            child: const AccountingApp(locale: Locale('zh')),
          ),
        ),
      );
      await device.see(find.byType(Image));
      await capture('gallery', expectedImages: 4);
      expect(find.text('添加到桌面'), findsNothing);
      await device.tap(find.text('预算进度'));
      await device.see(find.byType(Image));
      await capture('editor', expectedImages: 7);
      await device.tap(find.text('4 × 2'));
      await device.see(find.byType(Image));
      await device.tap(find.text('深色质感').first);
      await tester.pump(const Duration(milliseconds: 120));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 300)),
      );
      await capture('editor-dark-wide', expectedImages: 7);
      await device.tap(find.text('数据与操作'));
      await device.see(find.text('点击卡片'));
      await capture('editor-config');
      await device.tap(labeled('返回'));
      await device.tap(find.text('我的小组件'));
      await capture('instances');
      expect(find.text('添加到桌面'), findsNothing);
      expect(tester.takeException(), isNull);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      await database.close();
    }
  });
}
