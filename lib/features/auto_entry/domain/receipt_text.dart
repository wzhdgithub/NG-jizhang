import 'dart:convert';

import 'package:accounting/core/money/money.dart';
import 'package:accounting/features/auto_entry/domain/capture_candidate.dart';
import 'package:accounting/features/ledger/domain/ledger.dart';
import 'package:crypto/crypto.dart';

part 'payment_screenshot.dart';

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
final _standalone = RegExp(
  r'^([+-]?)\s*(?:[¥Yy]\s*)?([0-9OolI]{1,9}(?:,[0-9]{3})*\.[0-9OolI]{2})\s*元?$',
);
final _relative = RegExp(r'(今天|昨天|前天|(?:周|星期)[一二三四五六日天])\s*(\d{1,2}):(\d{2})');
final _monthDay = RegExp(
  r'(?<!\d)(\d{1,2})月(\d{1,2})日\s*(\d{1,2}):(\d{2})(?::(\d{2}))?',
);
final _account = RegExp(
  r'([\u3400-\u9fff]{2,16}(?:银行|信用社)[\u3400-\u9fff]{0,5}卡)'
  r'\s*[\(\[【]\s*([0-9OoIl]{4})\s*[\)\]】]?',
);
final _receiptPlatform = RegExp(r'微信支付|财付通|支付宝|云闪付|银联|支付凭证');

typedef ReceiptMatch = ({
  CaptureCandidate candidate,
  String? merchant,
  String? account,
  String? channel,
  String? order,
  String? status,
  String? clock,
  String? targetAccount,
  String? note,
  bool uncertain,
});

List<ReceiptMatch> parseReceiptImage({
  required String fingerprint,
  required String text,
  required DateTime seenAt,
  DateTime? screenshotAt,
  double? layoutConfidence,
}) {
  if (!captureFingerprint.hasMatch(fingerprint)) {
    throw const FormatException('Invalid receipt fingerprint');
  }
  final lines = _normalize(text)
      .split('\n')
      .map((value) => value.trim())
      .where((value) => value.isNotEmpty)
      .toList();
  final body = lines.join('\n');
  final provider = _receiptPlatform.stringMatch(body);
  final platform =
      (provider == null || provider == '财付通') &&
          body.contains('交易详情') &&
          body.contains('支付方式') &&
          !body.contains('QQ钱包')
      ? '微信支付'
      : provider;
  final paymentCards = _paymentCards(lines);
  final payments = paymentCards.isNotEmpty ? paymentCards : _paymentList(lines);
  if (payments.isNotEmpty) {
    return [
      for (final (i, payment) in payments.indexed)
        if (!_failed.hasMatch(payment.lines.join('\n')) &&
            !_foreignPayment.hasMatch(payment.lines.join('\n')))
          _fromPayment(
            payment,
            fingerprint,
            i,
            payments.length,
            seenAt,
            screenshotAt,
            platform,
            layoutConfidence,
          ),
    ];
  }
  if (_failed.hasMatch(body) || _foreignPayment.hasMatch(body)) return [];
  final cards = <List<String>>[];
  if (platform != null ||
      lines.where((line) => line.startsWith('使用')).length > 1) {
    var start = 0;
    for (final (index, line) in lines.indexed) {
      if (!_standalone.hasMatch(line)) continue;
      final section = lines.sublist(start, index + 1);
      if (section.any((row) => row.startsWith('使用') && row.endsWith('支付')) ||
          section.any(_relative.hasMatch)) {
        cards.add(section);
        start = index + 1;
      }
    }
  }
  final notification = cards.isNotEmpty;
  if (!notification) cards.add(lines);
  final matches = <ReceiptMatch>[];
  for (final (index, section) in cards.indexed) {
    final card = section.join('\n');
    final base = parseReceipt(
      fingerprint: fingerprint,
      text: card,
      capturedAt: seenAt,
    );
    final amount = notification
        ? _standalone.firstMatch(section.last)
        : section
              .map(_standalone.firstMatch)
              .whereType<RegExpMatch>()
              .where((match) => match[1]!.isNotEmpty)
              .singleOrNull;
    final corrected = amount?[2]
        ?.replaceAll(RegExp('[Oo]'), '0')
        .replaceAll(RegExp('[lI]'), '1');
    final isDetail = !notification && section.any(_paidDetail.hasMatch);
    final minor = isDetail ? _total(section) : _minor(corrected) ?? base.minor;
    final sign = amount?[1];
    final kind =
        base.kind ??
        (isDetail
            ? _paymentKind(section.where(_paidDetail.hasMatch).first) ??
                  _paymentKind(section.take(3).join(' '))
            : null) ??
        (sign == '+'
            ? TransactionKind.income
            : sign == '-' || notification
            ? TransactionKind.expense
            : null);
    if (minor == null && (!isDetail || kind == null)) continue;
    final accountMatch = _account.firstMatch(card);
    final account = accountMatch == null
        ? null
        : '${accountMatch[1]!.replaceFirst(RegExp(r'^(?:使用|支付方式)'), '')}'
              '(${accountMatch[2]!.replaceAll(RegExp('[Oo]'), '0').replaceAll(RegExp('[Il]'), '1')})';
    final amountIndex = section.indexWhere(_standalone.hasMatch);
    String? merchantLine(String raw) {
      final value = raw
          .replaceFirst(RegExp(r'^[^\u3400-\u9fffA-Za-z]+'), '')
          .replaceFirst(RegExp(r'^[A-Z]{1,2}\s+(?=[\u3400-\u9fff])'), '')
          .replaceFirst(RegExp(r'[^\u3400-\u9fffA-Za-z0-9)]+$'), '')
          .trim();
      if (!RegExp(r'^[\u3400-\u9fffA-Za-z][\u3400-\u9fffA-Za-z0-9· .]{1,30}$')
              .hasMatch(value) ||
          RegExp(
            r'详情|微信支付|支付宝|^支付|支付$|^使用|^商品|^当前状态|^账单|^服务|^交易|^附近|^小程序|储蓄卡|信用卡|借记卡|^收单机构|商户全称',
          ).hasMatch(value)) {
        return null;
      }
      return value;
    }

    String? merchant;
    if (amountIndex >= 0) {
      if (notification) {
        final prefix = section.take(amountIndex).toList();
        final payment = prefix.lastIndexWhere(
          (line) => line.startsWith('使用') || _account.hasMatch(line),
        );
        final time = prefix.lastIndexWhere(_relative.hasMatch);
        merchant = prefix
            .skip(time + 1)
            .take(
              (payment < 0 ? prefix.length - time - 1 : payment - time - 1)
                  .clamp(0, prefix.length),
            )
            .map(merchantLine)
            .whereType<String>()
            .lastOrNull;
      } else {
        final full = RegExp(r'(?:商户全称|商户名称|交易对方|收款方)\s*:?\s*([^\n]+)')
            .firstMatch(card)?[1];
        final short = section.map(merchantLine).whereType<String>().toList();
        merchant = full == null
            ? null
            : short.where((name) => full.contains(name)).firstOrNull;
        merchant ??= section
            .skip(amountIndex + 1)
            .take(2)
            .map(merchantLine)
            .whereType<String>()
            .firstOrNull;
        if (full != null && merchant != null) {
          merchant = _matchRegisteredName(merchant, full) ?? merchant;
        }
        merchant ??= full?.trim();
      }
    }
    final order = RegExp(r'交易(?:订单|单)号\s*:?\s*([0-9][0-9 \t]{9,40})')
        .firstMatch(card)
        ?.group(1)
        ?.replaceAll(RegExp(r'\s'), '');
    final status = RegExp(r'支付成功|收款成功|已退款|支付失败|待支付|已关闭').stringMatch(card);
    final date = _receiptDate(section, screenshotAt);
    final key = cards.length == 1
        ? fingerprint
        : sha256.convert(utf8.encode('$fingerprint:$index')).toString();
    matches.add((
      candidate: (
        fingerprint: key,
        source: CaptureSource.ocr,
        kind: kind,
        minor: minor,
        occurredAt: date,
        capturedAt: seenAt,
      ),
      merchant: merchant ?? _field(section, _merchantField),
      account:
          account ?? _field(section, _accountField, accepts: _outgoingAccount),
      channel: platform,
      order: order,
      status: status,
      clock: _clockText(section),
      targetAccount: _field(
        section,
        _accountField,
        accepts: (label) => !_outgoingAccount(label),
      ),
      note: _field(section, _noteField),
      uncertain:
          kind == null ||
          minor == null ||
          date == null ||
          (layoutConfidence != null && layoutConfidence < 55) ||
          status == '支付失败' ||
          status == '待支付' ||
          status == '已关闭',
    ));
  }
  return matches;
}

String? _matchRegisteredName(String display, String registered) {
  if (registered.contains(display)) return display;
  if (!RegExp(r'^[\u3400-\u9fff]{3,12}$').hasMatch(display)) return null;
  final width = display.length;
  final matches = <String>{};
  for (var offset = 0; offset + width <= registered.length; offset++) {
    final candidate = registered.substring(offset, offset + width);
    if (!candidate.startsWith(display.substring(0, 2)) &&
        !candidate.endsWith(display.substring(width - 2))) {
      continue;
    }
    var differences = 0;
    for (var index = 0; index < width; index++) {
      if (display[index] != candidate[index]) differences++;
    }
    if (differences == 1) matches.add(candidate);
  }
  return matches.singleOrNull;
}

DateTime? _relativeDate(String text, DateTime? reference) {
  if (reference == null) return null;
  final match = _relative.allMatches(text).lastOrNull;
  if (match == null) {
    final day = _monthDay.allMatches(text).lastOrNull;
    if (day == null) return null;
    final month = int.parse(day[1]!);
    final date = int.parse(day[2]!);
    final hour = int.parse(day[3]!);
    final minute = int.parse(day[4]!);
    final second = int.parse(day[5] ?? '0');
    if (hour > 23 || minute > 59 || second > 59) return null;
    var candidate = DateTime(reference.year, month, date, hour, minute, second);
    if (candidate.isAfter(reference)) {
      candidate = DateTime(
        reference.year - 1,
        month,
        date,
        hour,
        minute,
        second,
      );
    }
    return candidate.month == month && candidate.day == date ? candidate : null;
  }
  final hour = int.parse(match[2]!);
  final minute = int.parse(match[3]!);
  if (hour > 23 || minute > 59) return null;
  final label = match[1]!;
  const weekdays = '一二三四五六日';
  final days = switch (label) {
    '今天' => 0,
    '昨天' => 1,
    '前天' => 2,
    _ =>
      (reference.weekday -
              (weekdays.indexOf(
                    label.endsWith('天')
                        ? '日'
                        : label.substring(label.length - 1),
                  ) +
                  1)) %
          7,
  };
  final date = DateTime(
    reference.year,
    reference.month,
    reference.day - days,
    hour,
    minute,
  );
  if (date.isAfter(reference)) return null;
  return date;
}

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
    occurredAt: _date(body),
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
      .replaceAll(RegExp('[−﹣–—]'), '-')
      .replaceAll(RegExp('[．。](?=[0-9])'), '.')
      .replaceAll(_hanSpace, '')
      .replaceAll(RegExp(r'(?<=[0-9])[ \t]+(?=[0-9])(?!\d{1,2}:)'), '')
      .replaceAllMapped(_numberSpace, (match) => match[1]!);
}

int? _total(List<String> lines) {
  for (final label in [
    r'实付金额|实付|实际支付|实收金额|实收',
    r'支付金额|付款金额|收款金额|退款金额|提现金额|转账金额',
    r'交易金额',
    r'价税合计|合计金额|总计金额|总金额|应付金额|应付|合计|总计',
  ]) {
    final amount = RegExp(
      '(?:$label)'
      r'\s*[:]?\s*(?:人民币\s*)?[+-]?\s*¥?\s*[+-]?\s*'
      '($_baseNumber)(?![0-9.,])',
    );
    final alone = RegExp(
      '^'
      r'[+-]?\s*¥?\s*[+-]?\s*'
      '($_baseNumber)'
      r'\s*元?$',
    );
    final trailing = RegExp(
      '(?:$label)'
      r'\s*[:]?\s*$',
    );
    final candidates = <int>{};
    for (final (index, line) in lines.indexed) {
      if (_ignoredRow.hasMatch(line)) continue;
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
      if (!_ignoredRow.hasMatch(line))
        for (final hit in _exact.allMatches(line)) ?_minor(hit[1] ?? hit[2]),
  };
  if (explicit.isNotEmpty) return explicit.singleOrNull;
  return lines
      .map(_standalone.firstMatch)
      .whereType<RegExpMatch>()
      .where((match) => match[1]!.isNotEmpty)
      .map((match) => _minor(match[2]))
      .whereType<int>()
      .singleOrNull;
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

DateTime? _date(String text) {
  final dates = <DateTime>{};
  for (final match in _day.allMatches(text)) {
    final year = int.parse(match[1]!);
    final month = int.parse(match[2]!);
    final day = int.parse(match[3]!);
    final hour = int.tryParse(match[4] ?? '') ?? 0;
    final minute = int.tryParse(match[5] ?? '') ?? 0;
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
