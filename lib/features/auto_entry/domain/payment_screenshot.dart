part of 'receipt_text.dart';

final _paymentStatus = RegExp(
  r'^(?:交易成功|支付成功|付款成功|支付完成|收款成功|收款到账(?:成功)?|'
  r'转账成功|转账到账(?:成功)?|提现(?:到账)?成功|充值成功|还款成功|'
  r'退款(?:到账)?成功|已退款)[!！。>]*$',
);
final _ignoredRow = RegExp(
  r'优惠|抵扣|满减|立减|折扣|补贴|找零|积分|奖励|广告|推荐|余额|'
  r'手续费|税额|原价|优惠前|联系收款方|查看详情|支付消息|服务消息|订单号|单号',
);
final _clock = RegExp(r'(?<!\d)([01]?\d|2[0-3]):([0-5]\d)(?::[0-5]\d)?(?!\d)');
final _clockOnly = RegExp(
  r'^(?:今天|昨天|前天|(?:周|星期)[一二三四五六日天])?\s*'
  r'(?:[01]?\d|2[0-3]):[0-5]\d(?::[0-5]\d)?$',
);
final _displayAmount = RegExp(
  '^(?:([+-])\\s*)?(?:[¥Yy羊]\\s*)?(?:([+-])\\s*)?'
  '($_baseNumber)\\s*(?:元|CNY)?\$',
  caseSensitive: false,
);
final _paidDetail = RegExp(
  r'^(实付(?:金额)?|实际支付|实收(?:金额)?|'
  r'支付金额|付款金额|收款金额|退款金额|提现金额|转账金额|交易金额)\s*:?\s*',
);
final _failed = RegExp(r'支付失败|付款失败|交易失败|未支付|待支付|已关闭|已取消|退款中|提现中');
final _foreignPayment = RegExp(
  r'(?:[$€£]|美元|港币|港元|欧元|日元|新台币|人民币以外|'
  r'\b(?:USD|HKD|EUR|JPY|TWD|GBP|SGD|AUD|CAD|KRW|THB)\b)',
  caseSensitive: false,
);
final _accountField = RegExp(
  r'^(付款方式|支付方式|扣款账户|付款账户|转出账户|'
  r'收款账户|到账账户|转入账户|提现到|退款至|退款方式|入账账户)\s*:?\s*',
);
final _merchantField = RegExp(
  r'^(商户全称|商户名称|店铺名称|交易对方|'
  r'收款方(?!式)|付款方(?!式)|对方户名|商户)\s*:?\s*',
);
final _noteField = RegExp(r'^(?:交易备注|付款备注|商品说明|交易摘要|摘要|备注)\s*:?\s*');

typedef _Payment = ({
  int? minor,
  TransactionKind? kind,
  List<String> lines,
  String? status,
  String? merchant,
});

TransactionKind? _paymentKind(String text) {
  if (RegExp(r'退款|退回').hasMatch(text)) return TransactionKind.refund;
  if (RegExp(r'提现|转账|转入|转出|充值|还款').hasMatch(text)) {
    return TransactionKind.transfer;
  }
  if (RegExp(r'收款|收入|存入|贷记').hasMatch(text)) {
    return TransactionKind.income;
  }
  if (RegExp(r'付款|支付|支出|扣款|消费|借记').hasMatch(text)) {
    return TransactionKind.expense;
  }
  return null;
}

TransactionKind? _signedKind(RegExpMatch? amount) =>
    switch (amount?[1] ?? amount?[2]) {
      '+' => TransactionKind.income,
      '-' => TransactionKind.expense,
      _ => null,
    };

// Order creation and refund requests do not establish when money moved.
Iterable<String> _transactionRows(List<String> rows) =>
    rows.where((row) => !_nonTransactionTime.hasMatch(row));

final _nonTransactionTime = RegExp(r'创建时间|下单时间|订单创建|退款申请时间|物流信息');

DateTime? _receiptDate(List<String> rows, DateTime? screenshotAt) {
  final relevant = _transactionRows(rows);
  final labeled = relevant
      .where(RegExp(r'交易时间|支付时间|付款时间|扣款时间|到账时间|完成时间|退款时间').hasMatch)
      .toList();
  return _date(labeled.join('\n')) ??
      _date(relevant.join('\n')) ??
      _relativeDate(relevant.join('\n'), screenshotAt);
}

String? _field(
  List<String> rows,
  RegExp label, {
  bool Function(String)? accepts,
}) {
  for (final (index, row) in rows.indexed) {
    if (_paymentStatus.hasMatch(row)) continue;
    final match = label.firstMatch(row);
    if (match == null || (accepts != null && !accepts(match[0]!))) continue;
    final value = row.substring(match.end).trim();
    if (value.isNotEmpty) return value;
    if (index + 1 < rows.length &&
        !_accountField.hasMatch(rows[index + 1]) &&
        !_ignoredRow.hasMatch(rows[index + 1]) &&
        !_paymentStatus.hasMatch(rows[index + 1])) {
      return rows[index + 1];
    }
  }
  return null;
}

String? _cardTitle(String line) {
  final title = line
      .replaceFirst(RegExp(r'^[^\p{L}\p{N}]+', unicode: true), '')
      .replaceFirst(RegExp(r'^[A-Z]{1,2}\s+(?=[\u3400-\u9fff])'), '')
      .trim();
  if (title.length < 2 ||
      title.length > 64 ||
      !_merchantCharacters.hasMatch(title) ||
      _ignoredRow.hasMatch(title) ||
      _clock.hasMatch(title) ||
      _paymentStatus.hasMatch(title) ||
      _accountField.hasMatch(title) ||
      _day.hasMatch(title) ||
      RegExp(r'^(?:使用|交易详情|账单详情|支付凭证|当前状态|全部账单|本月|合计|总计)').hasMatch(title)) {
    return null;
  }
  return title;
}

final _merchantCharacters = RegExp(r'[\u3400-\u9fff]|[A-Za-z]{3}');

RegExpMatch? _displayMatch(String line) {
  if (_foreignPayment.hasMatch(line)) return null;
  return _displayAmount.firstMatch(line);
}

List<_Payment> _paymentCards(List<String> rows) {
  final starts = <({int start, int status, int? amount, String? title})>[];
  for (final (index, status) in rows.indexed) {
    if (!_paymentStatus.hasMatch(status)) continue;
    // A status in a detail field should be handled together with its amount.
    if (index > 0 &&
        RegExp(r'^(?:当前状态|交易状态|支付状态)\s*:?$').hasMatch(rows[index - 1])) {
      continue;
    }
    final from = starts.lastOrNull?.status ?? -1;
    var start = index;
    String? title;
    for (var i = index - 1; i > from && i >= index - 3; i--) {
      if (_clockOnly.hasMatch(rows[i]) || _day.hasMatch(rows[i])) {
        start = i;
        continue;
      }
      final candidate = _cardTitle(rows[i]);
      if (candidate != null) {
        title = candidate;
        start = i;
        break;
      }
      if (_displayMatch(rows[i]) != null) continue;
      break;
    }
    int? amount;
    for (var i = index + 1; i < rows.length && i <= index + 2; i++) {
      if (_displayMatch(rows[i]) != null) {
        amount = i;
        break;
      }
      if (!_paidDetail.hasMatch(rows[i])) break;
    }
    if (amount == null && index > 0 && _displayMatch(rows[index - 1]) != null) {
      amount = index - 1;
      start = start < amount ? start : amount;
    }
    starts.add((start: start, status: index, amount: amount, title: title));
  }
  if (starts.isEmpty) return [];
  return [
    for (final (index, card) in starts.indexed)
      if (card.amount != null || starts.length > 1)
        (
          minor: card.amount == null
              ? null
              : _minor(_displayMatch(rows[card.amount!])?[3]),
          kind:
              _paymentKind(rows[card.status]) ??
              (card.amount == null
                  ? null
                  : _signedKind(_displayMatch(rows[card.amount!]))) ??
              _paymentKind(card.title ?? ''),
          lines: rows.sublist(
            index == 0 && starts.length == 1 ? 0 : card.start,
            index + 1 == starts.length ? rows.length : starts[index + 1].start,
          ),
          status: rows[card.status],
          merchant: card.title,
        ),
  ];
}

List<_Payment> _paymentList(List<String> rows) {
  final amounts = <({int index, RegExpMatch amount, String title})>[];
  final inline = RegExp('^(.+?)\\s+(([+-])\\s*¥?\\s*$_baseNumber(?:元)?)\$');
  for (final (index, row) in rows.indexed) {
    if (_ignoredRow.hasMatch(row) ||
        _failed.hasMatch(row) ||
        _foreignPayment.hasMatch(row)) {
      continue;
    }
    final onRow = inline.firstMatch(row);
    final amount = _displayMatch(onRow?[2] ?? row);
    if (amount == null || (amount[1] == null && amount[2] == null)) continue;
    final title = onRow == null && index > 0
        ? _cardTitle(rows[index - 1])
        : _cardTitle(onRow?[1] ?? '');
    if (title != null) {
      amounts.add((index: index, amount: amount, title: title));
    }
  }
  if (amounts.length < 2 && !rows.any(RegExp(r'账单|交易明细|账户明细').hasMatch)) {
    return [];
  }
  return [
    for (final (position, item) in amounts.indexed)
      (
        minor: _minor(item.amount[3]),
        kind:
            _paymentKind(item.title) ??
            ((item.amount[1] ?? item.amount[2]) == '+'
                ? TransactionKind.income
                : TransactionKind.expense),
        lines: [
          if (item.index > 0 &&
              _day.hasMatch(rows[item.index - 1]) &&
              !_clock.hasMatch(rows[item.index - 1]))
            rows[item.index - 1],
          rows[item.index],
          if (item.index + 1 < rows.length &&
              (amounts.elementAtOrNull(position + 1)?.index ?? rows.length) >
                  item.index + 1 &&
              (_clock.hasMatch(rows[item.index + 1]) ||
                  _day.hasMatch(rows[item.index + 1])))
            rows[item.index + 1],
        ],
        status: null,
        merchant: item.title,
      ),
  ];
}

bool _outgoingAccount(String label) =>
    !RegExp(r'收款|到账|转入|提现到|退款至|入账').hasMatch(label);

String? _clockText(List<String> rows) {
  final match = _clock.allMatches(_transactionRows(rows).join('\n')).lastOrNull;
  return match == null ? null : '${match[1]!.padLeft(2, '0')}:${match[2]}';
}

ReceiptMatch _fromPayment(
  _Payment payment,
  String imageKey,
  int index,
  int count,
  DateTime seenAt,
  DateTime? screenshotAt,
  String? platform,
  double? confidence,
) {
  final text = payment.lines.join('\n');
  final date = _receiptDate(payment.lines, screenshotAt);
  final cashIn = payment.kind == TransactionKind.income;
  final account = _field(
    payment.lines,
    _accountField,
    accepts: (label) => _outgoingAccount(label) != cashIn,
  );
  return (
    candidate: (
      fingerprint: count == 1
          ? imageKey
          : sha256.convert(utf8.encode('$imageKey:$index')).toString(),
      source: CaptureSource.ocr,
      kind: payment.kind,
      minor: payment.minor,
      occurredAt: date,
      capturedAt: seenAt,
    ),
    merchant: _field(payment.lines, _merchantField) ?? payment.merchant,
    account: account,
    targetAccount: payment.kind == TransactionKind.transfer
        ? _field(
            payment.lines,
            _accountField,
            accepts: (label) => !_outgoingAccount(label),
          )
        : null,
    channel: platform,
    order: RegExp(r'(?:交易单号|订单号)\s*:?\s*([0-9]{10,40})').firstMatch(text)?[1],
    status: payment.status,
    clock: _clockText(payment.lines),
    note: _field(payment.lines, _noteField),
    uncertain:
        date == null ||
        payment.minor == null ||
        payment.kind == null ||
        (confidence != null && confidence < 55),
  );
}
