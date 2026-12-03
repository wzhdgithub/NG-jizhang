import 'dart:convert';
import 'dart:io';

import 'package:accounting/app/bootstrap/ledger_storage.dart';
import 'package:accounting/core/database/ledger_database.dart';
import 'package:accounting/features/auto_entry/application/android_features.dart';
import 'package:accounting/features/auto_entry/data/capture_inbox.dart';
import 'package:accounting/features/auto_entry/domain/receipt_text.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  const enabled = bool.fromEnvironment('ACCOUNTING_PRIVATE_RECEIPTS');
  testWidgets('private receipts are read offline and staged without posting', (
    tester,
  ) async {
    final parent = await androidLedgerDirectory();
    final expected = jsonDecode(
      await File.fromUri(
        parent.uri.resolve('private-receipt-expectations.json'),
      ).readAsString(),
    ) as Map<String, dynamic>;
    final groups = expected['groups'] as List<dynamic>;
    final directory = await parent.createTemp('receipt-qa-');
    final db = LedgerDatabase.open(
      File.fromUri(directory.uri.resolve('test.sqlite')),
    );
    try {
      final inbox = CaptureInbox(db);
      final amounts = <int>[];
      final evaluated = <Map<String, Object?>>[];
      for (final (index, items) in groups.indexed) {
        final timer = Stopwatch()..start();
        final file = File.fromUri(
          parent.uri.resolve('private-receipt-${index + 1}.jpg'),
        );
        final image = await file.readAsBytes();
        final raw = await androidFeatureChannel
            .invokeMapMethod<String, Object?>('ocr', image);
        final text = raw!['text'] as String;
        final fingerprint = raw['fingerprint'] as String;
        final matches = parseReceiptImage(
          fingerprint: fingerprint,
          text: text,
          seenAt: DateTime.now(),
        );
        final expectations = (items as List<dynamic>)
            .cast<Map<String, dynamic>>();
        final fields = <Map<String, bool>>[];
        for (final (row, match) in matches.indexed) {
          if (row >= expectations.length) break;
          final expected = expectations[row];
          final name = expected['merchant'] as String?;
          final account = expected['account'] as String?;
          final date = expected['date'] as String?;
          fields.add({
            if (name != null) 'merchant': match.merchant == name,
            if (account != null) 'account': match.account == account,
            if (date != null)
              'date': match.candidate.occurredAt == DateTime.parse(date),
            'amount': match.candidate.minor == expected['minor'],
            'direction': match.candidate.kind?.name == expected['kind'],
          });
          amounts.add(match.candidate.minor!);
        }
        evaluated.add({
          'count': matches.length,
          'expected': expectations.length,
          'textLines': (raw['lines'] as List<Object?>).length,
          'elapsedMs': timer.elapsedMilliseconds,
          'fields': fields,
        });
        await inbox.stageReceipts(matches, image: image, imageKey: fingerprint);
      }
      final pending = await inbox.list();
      final diagnostics = evaluated.toString();
      // Only timings and field-level booleans are sent to the test runner.
      debugPrint('OCR sample metrics $diagnostics');
      expect(
        evaluated.every((group) => group['count'] == group['expected']),
        isTrue,
        reason: diagnostics,
      );
      final failures = [
        for (final group in evaluated)
          for (final fields in (group['fields'] as List<Map<String, bool>>))
            for (final field in fields.entries)
              if (!field.value) field.key,
      ];
      expect(failures, isEmpty, reason: diagnostics);
      expect(
        pending.where((item) => item.similar).length,
        expected['similar'],
        reason: diagnostics,
      );
      expect(pending.where((item) => item.hasImage).length, amounts.length);
      expect(await db.rows('SELECT id FROM transactions'), isEmpty);
    } finally {
      await db.close();
      await directory.delete(recursive: true);
    }
  }, skip: !enabled);
}
