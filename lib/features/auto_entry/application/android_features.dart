import 'dart:async';

import 'package:accounting/app/bootstrap/ledger_storage.dart';
import 'package:accounting/core/money/money.dart';
import 'package:accounting/features/auto_entry/data/capture_inbox.dart';
import 'package:accounting/features/auto_entry/domain/capture_candidate.dart';
import 'package:accounting/features/auto_entry/domain/receipt_text.dart';
import 'package:accounting/features/ledger/application/extension_actions.dart';
import 'package:accounting/features/ledger/application/ledger_view_models.dart';
import 'package:accounting/features/ledger/data/drift_ledger_repository.dart';
import 'package:accounting/features/ledger/domain/ledger.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

const androidFeatureChannel = MethodChannel(
  'dev.localfinance.accounting/android-features',
);

final captureInboxProvider = Provider(
  (ref) => CaptureInbox(ref.watch(ledgerDatabaseProvider)),
);
final captureRevisionProvider = NotifierProvider<LedgerRevision, int>(
  LedgerRevision.new,
);
final pendingCaptureCountProvider = FutureProvider.autoDispose((ref) {
  ref.watch(captureRevisionProvider);
  return ref.watch(captureInboxProvider).pendingCount();
});
final pendingCaptureProvider = FutureProvider.autoDispose.family((
  ref,
  int limit,
) {
  ref.watch(captureRevisionProvider);
  return ref.watch(captureInboxProvider).list(limit: limit);
});
final androidFeatureStateProvider = FutureProvider.autoDispose((ref) async {
  final native = await androidFeatureChannel.invokeMapMethod<String, Object?>(
    'state',
  );
  if (native == null) throw StateError('Missing Android integration state');
  return (
    paymentEnabled: native['paymentEnabled'] == true,
    paymentAccess: native['paymentAccess'] == true,
    daily: native['daily'] as int,
    notices: native['notices'] == true,
    shared: native['shared'] == true,
    shareBusy: native['shareBusy'] == true,
    shareFailed: native['shareFailed'] == true,
  );
});

final androidFeaturesProvider = Provider(
  (ref) => AndroidFeatureActions(
    ref.watch(captureInboxProvider),
    ref.watch(ledgerRepositoryProvider),
    () {
      if (!ref.mounted) return;
      ref.read(captureRevisionProvider.notifier).changed();
      ref.invalidate(androidFeatureStateProvider);
    },
  ),
);

final class AndroidFeatureActions {
  AndroidFeatureActions(this._inbox, this._ledger, this._changed);
  final CaptureInbox _inbox;
  final DriftLedgerRepository _ledger;
  final void Function() _changed;
  Future<void> _creditChanges = Future.value();

  Future<void> receive() async {
    final queued = await androidFeatureChannel
        .invokeListMethod<Map<Object?, Object?>>('pullPayments');
    if (queued == null || queued.isEmpty) return;
    final items = queued.map(readPaymentNotice).toList();
    await _inbox.stage(items, consent: true);
    await androidFeatureChannel.invokeMethod<void>('ackPayments', {
      'keys': items.map((item) => item.fingerprint).toList(),
    });
    _changed();
  }

  Future<({List<CaptureCandidate> items, int failed, int duplicates})?> scan({
    required bool shared,
    void Function(int done, int total)? progress,
    bool Function()? canceled,
  }) async {
    final candidates = <CaptureCandidate>[];
    var failed = 0;
    var duplicates = 0;
    Future<void> accept(
      Map<String, Object?> reply, {
      DateTime? screenshotAt,
      Uint8List? image,
    }) async {
      final lines = reply['lines'];
      final confidence = <num>[
        if (lines is List<Object?>)
          for (final line in lines)
            if (line is List<Object?> && line.length == 6 && line[5] is num)
              line[5] as num,
      ];
      final matches = parseReceiptImage(
        fingerprint: reply['fingerprint'] as String,
        text: reply['text'] as String,
        seenAt: DateTime.now(),
        screenshotAt: screenshotAt,
        layoutConfidence: confidence.isEmpty
            ? null
            : confidence.fold<num>(0, (sum, value) => sum + value) /
                  confidence.length,
      );
      if (reply['partial'] == true && matches.isNotEmpty) failed++;
      if (matches.isEmpty) {
        failed++;
        return;
      }
      await _inbox.stageReceipts(
        matches,
        imageKey: reply['fingerprint'] as String,
        image: image,
      );
      for (final match in matches) {
        final item = await _inbox.pending(match.candidate.fingerprint);
        if (item == null ||
            candidates.any((row) => row.fingerprint == item.fingerprint)) {
          duplicates++;
        } else {
          candidates.add(item);
        }
      }
      _changed();
    }

    if (shared) {
      final reply = await androidFeatureChannel
          .invokeMapMethod<String, Object?>('ocrShared');
      if (reply == null) return null;
      await accept(reply, image: reply['image'] as Uint8List?);
      if (failed == 0) {
        await androidFeatureChannel.invokeMethod<void>('ackShared', {
          'fingerprint': reply['fingerprint'],
        });
      }
    } else {
      final count = await receiptChannel.invokeMethod<int>('pickBatch');
      if (count == null || count == 0) return null;
      progress?.call(0, count);
      try {
        for (var i = 0; i < count && canceled?.call() != true; i++) {
          try {
            final picked = await receiptChannel
                .invokeMapMethod<String, Object?>('nextBatchImage');
            final image = picked?['image'];
            if (image is! Uint8List) {
              throw const FormatException('Missing image');
            }
            final reply = await androidFeatureChannel
                .invokeMapMethod<String, Object?>('ocr', image);
            if (reply == null) {
              throw const FormatException('Missing OCR result');
            }
            if (canceled?.call() == true) break;
            final date = picked?['screenshotAt'] as String?;
            final reference = date == null || date.length != 19
                ? null
                : DateTime.tryParse(
                    date.replaceRange(
                      0,
                      10,
                      date.substring(0, 10).replaceAll(':', '-'),
                    ),
                  );
            await accept(reply, screenshotAt: reference, image: image);
          } on PlatformException {
            failed++;
          } on FormatException {
            failed++;
          }
          progress?.call(i + 1, count);
        }
      } finally {
        await receiptChannel.invokeMethod<void>('cancelBatch');
      }
    }
    return (items: candidates, failed: failed, duplicates: duplicates);
  }

  Future<void> dismiss(String key) async {
    await _inbox.dismiss(key);
    _changed();
  }

  Future<void> confirmBatch({
    required String book,
    required String account,
    required Map<TransactionKind, String> categories,
    required List<CaptureCandidate> rows,
  }) async {
    await _inbox.db.transaction(() async {
      for (final item in rows) {
        final latest = await _inbox.pending(item.fingerprint);
        final date = item.occurredAt;
        final minor = item.minor;
        final category = categories[item.kind];
        if (latest != item ||
            date == null ||
            minor == null ||
            category == null ||
            (item.kind != TransactionKind.income &&
                item.kind != TransactionKind.expense)) {
          throw const LedgerException(LedgerError.staleVersion);
        }
        final amount = AccountAmount(account, Money(captureCurrency, minor));
        final allocations = [(categoryId: category, minor: minor)];
        final hints = await _inbox.hints(item.fingerprint);
        await _ledger.commitEntryDraft(
          bookId: book,
          scope: 'capture:${item.fingerprint}',
          attemptId: item.fingerprint,
          occurredAt: date,
          memo: [
            hints?.merchant,
            hints?.note,
          ].whereType<String>().toSet().join(' · '),
          captureKey: item.fingerprint,
          draft: item.kind == TransactionKind.income
              ? CashFlow.income(amount, allocations)
              : CashFlow.expense(amount, allocations),
        );
      }
    });
    _changed();
  }

  Future<void> syncCreditReminders() {
    final next = _creditChanges.then((_) async {
      final days = await _ledger.creditReminderDays();
      await androidFeatureChannel.invokeMethod<void>('creditDays', {
        'days': days,
      });
    });
    _creditChanges = next.catchError((Object _) {});
    return next;
  }
}
