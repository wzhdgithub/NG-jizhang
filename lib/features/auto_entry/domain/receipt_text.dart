import 'package:accounting/core/money/money.dart';
import 'package:accounting/features/auto_entry/domain/capture_candidate.dart';
import 'package:accounting/features/ledger/domain/ledger.dart';

final _hanSpace = RegExp(r'(?<=[\u3400-\u9fff])[ \t]+(?=[\u3400-\u9fff])');
final _numberSpace = RegExp(r'(?<=[0-9])[ \t]*([.,])[ \t]*(?=[0-9])');
final _nonOrdinary = RegExp(r'退款|转账|提现|还款|红包|充值|支付失败|未支付|待支付');
final _baseNumber = r'[0-9]{1,10}(?:,[0-9]{3})*(?:\.[0-9]{1,2})?';
final _exact = RegExp(
  '(?<![0-9.,])($_baseNumber)(?![0-9.,])'
  r'\s*元|¥\s*('
  '$_baseNumber)(?![0-9.,])',
);
final _day = RegExp(
  r'(?<!\d)(20\d{2})[-/年](\d{1,2})[-/月](\d{1,2})(?:日)?'
  r'(?:[ T]+(\d{1,2}):(\d{2})(?::(\d{2}))?)?(?!\d)',
);

CaptureCandidate parseReceipt({
  required String fingerprint,
  required String text,
  required DateTime capturedAt,
}) {
  if (!captureFingerprint.hasMatch(fingerprint)) {
    throw const FormatException('Invalid receipt fingerprint');
  }
  final lines = _normalize(text)
      .split('\n')
      .map((line) => line.trim())
      .where((line) => line.isNotEmpty)
      .toList();
  final body = lines.join('\n');
  final eligible = !_nonOrdinary.hasMatch(body);
  final income = RegExp(r'收款成功|收款到账|收款金额|实收金额').hasMatch(body);
  final expense = RegExp(r'付款成功|支付成功|支付凭证|实付|应付|小票|合计|总计').hasMatch(body);
  final kind = !eligible || income == expense
      ? null
      : (income ? TransactionKind.income : TransactionKind.expense);
  return (
    fingerprint: fingerprint,
    source: CaptureSource.ocr,
    kind: kind,
    minor: eligible ? _total(lines) : null,
    occurredAt: _date(body, capturedAt),
    capturedAt: capturedAt,
  );
}

String _normalize(String text) {
  final partial = String.fromCharCodes(
    text.runes.map(
      (rune) => switch (rune) {
        >= 0xff01 && <= 0xff5e => rune - 0xfee0,
        0xffe5 => 0xa5,
        0x3000 || 0xa0 => 0x20,
        _ => rune,
      },
    ),
  );
  return partial
      .replaceAll(_hanSpace, '')
      .replaceAllMapped(_numberSpace, (match) => match[1]!);
}

int? _total(List<String> lines) {
  for (final label in [
    r'实付金额|实付|实际支付|实收金额|实收|支付金额|付款金额|收款金额',
    r'价税合计|合计金额|总计金额|总金额|应付金额|应付|合计|总计',
  ]) {
    final amount = RegExp(
      '(?:$label)'
      r'\s*[:]?\s*(?:人民币\s*)?¥?\s*'
      '($_baseNumber)(?![0-9.,])',
    );
    final alone = RegExp(
      '^'
      r'¥?\s*'
      '($_baseNumber)'
      r'\s*元?$',
    );
    final trailing = RegExp(
      '(?:$label)'
      r'\s*[:]?\s*$',
    );
    final candidates = <int>{};
    for (final (index, line) in lines.indexed) {
      for (final match in amount.allMatches(line)) {
        if (_minor(match[1]) case final value?) candidates.add(value);
      }
      if (trailing.hasMatch(line) && index + 1 < lines.length) {
        final value = _minor(alone.firstMatch(lines[index + 1])?[1]);
        if (value != null) candidates.add(value);
      }
    }
    if (candidates.isNotEmpty) return candidates.singleOrNull;
  }
  final explicit = {
    for (final line in lines)
      if (!RegExp(r'优惠|找零|余额|折扣|税额').hasMatch(line))
        for (final hit in _exact.allMatches(line)) ?_minor(hit[1] ?? hit[2]),
  };
  return explicit.singleOrNull;
}

int? _minor(String? source) {
  if (source == null) return null;
  try {
    final money = Money.parse(captureCurrency, source.replaceAll(',', ''));
    return money.minor > 0 ? money.minor : null;
  } on FormatException {
    return null;
  } on RangeError {
    return null;
  }
}

DateTime? _date(String text, DateTime fallback) {
  final dates = <DateTime>{};
  for (final match in _day.allMatches(text)) {
    final year = int.parse(match[1]!);
    final month = int.parse(match[2]!);
    final day = int.parse(match[3]!);
    final hour = int.tryParse(match[4] ?? '') ?? fallback.hour;
    final minute = int.tryParse(match[5] ?? '') ?? fallback.minute;
    final seconds = int.tryParse(match[6] ?? '') ?? 0;
    final result = DateTime(year, month, day, hour, minute, seconds);
    if (result.year == year &&
        result.month == month &&
        result.day == day &&
        result.hour == hour &&
        result.minute == minute &&
        result.second == seconds) {
      dates.add(result);
    }
  }
  return dates.singleOrNull;
}
