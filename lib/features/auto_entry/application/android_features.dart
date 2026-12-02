import 'dart:async';

import 'package:accounting/app/bootstrap/ledger_storage.dart';
import 'package:accounting/features/auto_entry/data/capture_inbox.dart';
import 'package:accounting/features/auto_entry/domain/capture_candidate.dart';
import 'package:accounting/features/auto_entry/domain/receipt_text.dart';
import 'package:accounting/features/ledger/application/extension_actions.dart';
import 'package:accounting/features/ledger/application/ledger_view_models.dart';
import 'package:accounting/features/ledger/data/drift_ledger_repository.dart';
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

  Future<({CaptureCandidate? item})?> scan({required bool shared}) async {
    final Map<String, Object?>? reply;
    if (shared) {
      reply = await androidFeatureChannel.invokeMapMethod('ocrShared');
    } else {
      final picked = await receiptChannel.invokeMapMethod<String, Uint8List>(
        'pick',
      );
      if (picked == null) return null;
      final image = picked['image'];
      if (image == null) throw const FormatException('Missing image');
      reply = await androidFeatureChannel.invokeMapMethod('ocr', image);
    }
    if (reply == null) return null;
    final item = parseReceipt(
      fingerprint: reply['fingerprint'] as String,
      text: reply['text'] as String,
      capturedAt: DateTime.now(),
    );
    await _inbox.stage([item], consent: false);
    if (shared) {
      await androidFeatureChannel.invokeMethod<void>('ackShared', {
        'fingerprint': item.fingerprint,
      });
    }
    _changed();
    return (item: await _inbox.pending(item.fingerprint));
  }

  Future<void> dismiss(String key) async {
    await _inbox.dismiss(key);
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
