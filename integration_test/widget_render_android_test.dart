import 'dart:convert';
import 'dart:ui' as ui;

import 'package:accounting/core/database/ledger_database.dart';
import 'package:accounting/features/desktop_widgets/application/widget_data.dart';
import 'package:accounting/features/ledger/domain/ledger.dart';
import 'package:accounting/features/ledger/domain/ledger_management.dart';
import 'package:accounting/features/ledger/data/drift_ledger_repository.dart';
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import '../test/support/ledger_fixture.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'Android applies the shared preview for every provider, size and theme',
    (tester) async {
      final db = LedgerDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final fixture = await LedgerFixture.create(db);
      final now = DateTime.now();
      await fixture.post(
        CashFlow.income(LedgerFixture.amount(fixture.cash, 450000), [
          LedgerFixture.split(fixture.salary, 450000),
        ]),
        occurredAt: now,
      );
      await fixture.post(fixture.expense(8650), occurredAt: now);
      await fixture.repo.saveBudget(
        bookId: fixture.book.id,
        categoryId: null,
        range: calendarMonth(now),
        minor: 400000,
        monthly: true,
        rollover: false,
      );
      final snapshots = await WidgetData(db, fixture.repo, now, 'en').batch({
        for (final kind in widgetKinds)
          kind: {
            'kind': kind,
            'book': fixture.book.id,
            if (kind == 'goal') ...{
              'wallet': fixture.cash.id,
              'target': '500000',
            },
          },
      });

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
}
