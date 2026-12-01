import 'dart:convert';
import 'dart:typed_data';

import 'package:accounting/core/money/money.dart';
import 'package:accounting/features/ledger/domain/ledger.dart';
import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:csv/csv.dart';
import 'package:xml/xml.dart';

enum SheetSource { csv, wechat, alipay }

enum ImportField { date, amount, kind, memo, id, account, category, currency }

enum ImportIssue {
  missing,
  invalidDate,
  invalidAmount,
  unsupportedKind,
  otherCurrency,
  paymentStatus,
  duplicate,
  suspected,
}

typedef SheetLine = ({int row, List<String> cells});
typedef ImportSheet = ({
  SheetSource source,
  List<String> header,
  List<SheetLine> lines,
  int? xlsxEpoch,
});
typedef ParsedLine = ({
  int row,
  DateTime date,
  Money money,
  TransactionKind kind,
  String memo,
  String sourceType,
  String sourceKey,
  String? exportedId,
  String? account,
  String? category,
});
typedef ImportParseResult = ({
  List<ParsedLine> entries,
  Map<int, ImportIssue> issues,
});

const maxImportBytes = 24 * 1024 * 1024;

ImportSheet parseCsv(String contents) {
  final text = contents.startsWith('\uFEFF') ? contents.substring(1) : contents;
  final normalized = text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
  final rows = const CsvToListConverter(
    eol: '\n',
    shouldParseNumbers: false,
    allowInvalid: false,
  ).convert(normalized);
  return _sheet([
    for (final row in rows) [for (final cell in row) '$cell'],
  ], null);
}

ImportSheet parseXlsx(Uint8List bytes) {
  if (bytes.length > maxImportBytes) {
    throw const FormatException('Workbook too large');
  }
  final headers = <String, ZipFileHeader>{};
  var size = 0;
  for (final header in ZipDirectory().headers(
    InputMemoryStream(bytes),
    verify: true,
  )) {
    size += header.uncompressedSize;
    if (headers.length >= 200 || size > 60 * 1024 * 1024) {
      throw const FormatException('Workbook too large');
    }
    if (headers.containsKey(header.filename)) {
      throw const FormatException('Duplicate workbook entry');
    }
    headers[header.filename] = header;
  }
  XmlDocument read(String name) {
    final header = headers[name];
    final file = header?.file;
    if (file == null ||
        file.filename != name ||
        file.uncompressedSize != header!.uncompressedSize ||
        (file.compressionMethod != CompressionType.none &&
            file.compressionMethod != CompressionType.deflate)) {
      throw const FormatException('Invalid workbook entry');
    }
    file.verify = true;
    file.throwOnError = true;
    final content = utf8.decode(file.getStream().toUint8List());
    if (content.contains('<!DOCTYPE') || content.contains('<!ENTITY')) {
      throw const FormatException('Unsafe XML');
    }
    return XmlDocument.parse(content);
  }

  final workbook = read('xl/workbook.xml');
  final first = workbook.findAllElements('sheet').first;
  final id = first.attributes
      .firstWhere((attribute) => attribute.name.local == 'id')
      .value;
  final relation = read('xl/_rels/workbook.xml.rels')
      .findAllElements('Relationship')
      .singleWhere((element) => element.getAttribute('Id') == id);
  final target = relation.getAttribute('Target')!;
  final path = target.startsWith('/') ? target.substring(1) : 'xl/$target';
  if (!RegExp(r'^xl/worksheets/[a-zA-Z0-9_-]+\.xml$').hasMatch(path)) {
    throw const FormatException('Unsupported worksheet path');
  }
  final shared = headers.containsKey('xl/sharedStrings.xml')
      ? read('xl/sharedStrings.xml')
            .findAllElements('si')
            .map(_xmlText)
            .toList()
      : const <String>[];
  final mode = workbook
      .findAllElements('workbookPr')
      .firstOrNull
      ?.getAttribute('date1904');
  final rows = <List<String>>[];
  for (final row in read(path).findAllElements('row')) {
    if (rows.length >= 100100) throw const FormatException('Too many rows');
    final values = <String>[];
    for (final cell in row.findElements('c')) {
      final address = cell.getAttribute('r') ?? '';
      final columnText = RegExp(r'^[A-Z]{1,3}').stringMatch(address);
      if (columnText == null) throw const FormatException('Invalid cell');
      final index =
          columnText.codeUnits.fold(
            0,
            (count, value) => count * 26 + value - 64,
          ) -
          1;
      if (index >= 160) throw const FormatException('Too many columns');
      while (values.length <= index) {
        values.add('');
      }
      if (cell.getElement('f') != null) continue;
      final value = cell.getElement('v')?.innerText ?? '';
      values[index] = switch (cell.getAttribute('t')) {
        's' => shared[int.parse(value)],
        'inlineStr' => _xmlText(cell),
        'e' => '',
        _ => value,
      };
    }
    rows.add(values);
  }
  return _sheet(rows, mode == '1' || mode == 'true' ? 1904 : 1900);
}

String _xmlText(XmlElement node) =>
    node.findAllElements('t').map((text) => text.innerText).join();

ImportSheet _sheet(List<List<String>> rows, int? xlsxEpoch) {
  if (rows.isEmpty || rows.length > 100100) {
    throw const FormatException('Invalid number of rows');
  }
  for (final (index, row) in rows.take(100).indexed) {
    final columns = row.map(_trim).toList();
    final names = columns.toSet();
    final source = names.containsAll(['交易时间', '交易单号', '收/支', '金额(元)', '当前状态'])
        ? SheetSource.wechat
        : names.containsAll(['交易时间', '交易订单号', '收/支', '金额', '交易状态'])
        ? SheetSource.alipay
        : null;
    if (source != null) {
      return _withHeader(rows, index, columns, source, xlsxEpoch);
    }
  }
  final index = rows.indexWhere(
    (row) => row.any((value) => value.trim().isNotEmpty),
  );
  if (index == -1) throw const FormatException('Missing header');
  return _withHeader(
    rows,
    index,
    rows[index].map(_trim).toList(),
    SheetSource.csv,
    xlsxEpoch,
  );
}

ImportSheet _withHeader(
  List<List<String>> rows,
  int start,
  List<String> header,
  SheetSource source,
  int? epoch,
) {
  if (header.length < 3 || header.length > 160) {
    throw const FormatException('Invalid columns');
  }
  return (
    source: source,
    header: header,
    xlsxEpoch: epoch,
    lines: [
      for (var i = start + 1; i < rows.length; i++)
        if (rows[i].any((value) => value.trim().isNotEmpty))
          (row: i + 1, cells: rows[i]),
    ],
  );
}

Map<ImportField, int> suggestedMapping(ImportSheet sheet) {
  final names = <ImportField, List<String>>{
    ImportField.date: ['occurred_at', 'date', '交易时间', '日期', '时间'],
    ImportField.amount: ['amount', '金额', '金额(元)'],
    ImportField.kind: ['kind', 'type', '收/支', '类型'],
    ImportField.memo: ['memo', 'note', '备注', '商品', '商品说明'],
    ImportField.id: ['id', 'entry_id', '交易单号', '交易订单号'],
    ImportField.account: ['account', '账户'],
    ImportField.category: ['category', '分类'],
    ImportField.currency: ['currency', '币种'],
  };
  return {
    for (final (index, name) in sheet.header.indexed)
      for (final field in names.entries)
        if (field.value.any((item) => item == name.toLowerCase()))
          field.key: index,
  };
}

ImportParseResult parseEntries(
  ImportSheet sheet,
  Map<ImportField, int> mapping,
  Currency currency,
) {
  final seen = <String>{};
  final entries = <ParsedLine>[];
  final issues = <int, ImportIssue>{};
  final exported = sheet.header.contains('accounting_csv_v1');
  for (final line in sheet.lines) {
    String at(int? i) => i != null && i >= 0 && i < line.cells.length
        ? _trim(line.cells[i])
        : '';
    String field(ImportField f) => at(mapping[f]);
    String named(String header) => at(sheet.header.indexOf(header));
    final amount = field(ImportField.amount);
    final dateText = field(ImportField.date);
    final direction = field(ImportField.kind);
    final key = field(ImportField.id);
    final provider = sheet.source != SheetSource.csv;
    if (amount.isEmpty && dateText.isEmpty && direction.isEmpty) continue;
    if (amount.isEmpty ||
        dateText.isEmpty ||
        direction.isEmpty ||
        (provider && key.isEmpty)) {
      issues[line.row] = ImportIssue.missing;
      continue;
    }
    final kind = switch (direction.toLowerCase()) {
      '支出' || 'expense' => TransactionKind.expense,
      '收入' || 'income' => TransactionKind.income,
      _ => null,
    };
    final business = named(
      sheet.source == SheetSource.wechat ? '交易类型' : '交易分类',
    );
    if ((exported && (int.tryParse(named('split_count')) ?? 0) > 1) ||
        kind == null ||
        (provider &&
            RegExp('退款|退回|退还|转账|提现|充值|还款|还贷|借入|借出|理财转').hasMatch(business))) {
      issues[line.row] = ImportIssue.unsupportedKind;
      continue;
    }
    final status = named(sheet.source == SheetSource.wechat ? '当前状态' : '交易状态');
    if (provider &&
        !const {
          '支付成功',
          '交易成功',
          '已收款',
          '已收钱',
          '已领取',
          '收款成功',
          '已存入零钱',
        }.contains(status)) {
      issues[line.row] = ImportIssue.paymentStatus;
      continue;
    }
    final code = field(ImportField.currency).toUpperCase();
    if ((provider && currency.code != 'CNY') ||
        (code.isNotEmpty && code != currency.code)) {
      issues[line.row] = ImportIssue.otherCurrency;
      continue;
    }
    final date = _parseDate(dateText, sheet.xlsxEpoch, chinaTime: provider);
    if (date == null) {
      issues[line.row] = ImportIssue.invalidDate;
      continue;
    }
    Money money;
    try {
      final normalized = amount.replaceFirst(RegExp(r'^[¥￥]\s*'), '');
      final value = RegExp(r'^\d{1,3}(,\d{3})+(\.\d+)?$').hasMatch(normalized)
          ? normalized.replaceAll(',', '')
          : normalized;
      money = Money.parse(currency, value);
      if (money.minor <= 0) throw const FormatException();
    } on FormatException {
      issues[line.row] = ImportIssue.invalidAmount;
      continue;
    } on RangeError {
      issues[line.row] = ImportIssue.invalidAmount;
      continue;
    }
    String unescape(String text) =>
        exported && RegExp(r"^'\s*[=+\-@]").hasMatch(text)
        ? text.substring(1)
        : text;
    final userMemo = unescape(field(ImportField.memo));
    final subject = named(sheet.source == SheetSource.wechat ? '商品' : '商品说明');
    final counterparty = named('交易对方');
    final memo = provider
        ? [
            counterparty,
            subject,
            userMemo,
          ].where((s) => s.isNotEmpty && s != '/').toSet().join(' · ')
        : userMemo;
    final type = 'import-${sheet.source.name}';
    final fingerprint = jsonEncode([
      date.millisecondsSinceEpoch,
      money.minor,
      currency.code,
      kind.name,
      memo,
    ]);
    final token = sha256
        .convert(utf8.encode(key.isEmpty ? 'values:$fingerprint' : 'id:$key'))
        .toString();
    if (!seen.add(token)) {
      issues[line.row] = ImportIssue.duplicate;
      continue;
    }
    entries.add((
      row: line.row,
      date: date,
      money: money,
      kind: kind,
      memo: memo,
      sourceType: type,
      sourceKey: token,
      exportedId: exported && key.isNotEmpty ? key : null,
      account: _nonEmpty(unescape(field(ImportField.account))),
      category: _nonEmpty(unescape(field(ImportField.category))),
    ));
  }
  return (entries: entries, issues: issues);
}

String? _nonEmpty(String value) => value.isEmpty ? null : value;

DateTime? _parseDate(String text, int? xlsxEpoch, {required bool chinaTime}) {
  final number = RegExp(r'^(\d{1,6})(?:\.(\d+))?$').firstMatch(text);
  if (number != null && xlsxEpoch != null) {
    final digits = number[2] ?? '';
    if (digits.length > 32) return null;
    final fraction = digits.isEmpty ? BigInt.zero : BigInt.parse(digits);
    final ms =
        (fraction * BigInt.from(86400000) ~/ BigInt.from(10).pow(digits.length))
            .toInt();
    final days = int.parse(number[1]!);
    if (days > 100000 || (xlsxEpoch == 1900 && days < 61)) return null;
    final base = xlsxEpoch == 1904
        ? DateTime.utc(1904)
        : DateTime.utc(1899, 12, 30);
    final value = base.add(Duration(days: days, milliseconds: ms));
    return chinaTime
        ? value.subtract(const Duration(hours: 8))
        : DateTime(
            value.year,
            value.month,
            value.day,
            value.hour,
            value.minute,
            value.second,
            value.millisecond,
          );
  }
  final match = RegExp(
    r'^(\d{4})[-/](\d{1,2})[-/](\d{1,2})[T ](\d{1,2}):(\d{2})(?::(\d{2})(?:\.(\d{1,6}))?)?(Z|[+-]\d{2}:\d{2})?$',
  ).firstMatch(text);
  if (match == null) return null;
  int n(int i) => int.parse(match[i] ?? '0');
  final ms = int.parse((match[7] ?? '').padRight(3, '0').substring(0, 3));
  final civil = DateTime.utc(n(1), n(2), n(3), n(4), n(5), n(6), ms);
  if (civil.year != n(1) ||
      civil.month != n(2) ||
      civil.day != n(3) ||
      civil.hour != n(4) ||
      civil.minute != n(5) ||
      civil.second != n(6)) {
    return null;
  }
  final zone = match[8];
  if (zone == 'Z') return civil;
  if (zone != null) {
    final hours = int.parse(zone.substring(1, 3));
    final minutes = int.parse(zone.substring(4));
    if (hours > 23 || minutes > 59) return null;
    return civil.subtract(
      Duration(
        minutes: (hours * 60 + minutes) * (zone.startsWith('-') ? -1 : 1),
      ),
    );
  }
  if (chinaTime) return civil.subtract(const Duration(hours: 8));
  final local = DateTime(n(1), n(2), n(3), n(4), n(5), n(6), ms);
  return local.hour == n(4) && local.minute == n(5) ? local : null;
}

String _trim(String input) =>
    input.trim().replaceFirst(RegExp(r'^[\uFEFF\`]+'), '').trim();

String spreadsheetCell(String value) =>
    RegExp(r'^\s*[=+\-@]').hasMatch(value) ? "'$value" : value;
