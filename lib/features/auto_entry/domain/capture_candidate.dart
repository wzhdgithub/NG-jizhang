import 'package:accounting/core/money/money.dart';
import 'package:accounting/features/ledger/domain/ledger.dart';

enum CaptureSource { wechat, alipay, ocr }

final captureFingerprint = RegExp(r'^[a-f0-9]{64}$');
final captureCurrency = Currency('CNY', 2);

typedef CaptureCandidate = ({
  String fingerprint,
  CaptureSource source,
  TransactionKind? kind,
  int? minor,
  DateTime? occurredAt,
  DateTime capturedAt,
});

CaptureCandidate readPaymentNotice(Map<Object?, Object?> notice) {
  final fingerprint = notice['fingerprint'] as String;
  final source = CaptureSource.values.byName(notice['source'] as String);
  final kind = TransactionKind.values.byName(notice['kind'] as String);
  final minor = notice['minor'] as int;
  final occurredAt = DateTime.fromMillisecondsSinceEpoch(notice['at'] as int);
  if (!captureFingerprint.hasMatch(fingerprint) ||
      source == CaptureSource.ocr ||
      (kind != TransactionKind.income && kind != TransactionKind.expense) ||
      minor < 1 ||
      minor > 999999999999) {
    throw const FormatException('Invalid payment candidate');
  }
  return (
    fingerprint: fingerprint,
    source: source,
    kind: kind,
    minor: minor,
    capturedAt: occurredAt,
    occurredAt: occurredAt,
  );
}
