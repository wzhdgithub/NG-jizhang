import 'dart:convert';
import 'dart:typed_data';

import 'package:accounting/core/money/money.dart';
import 'package:accounting/features/ledger/domain/ledger.dart';
import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:csv/csv.dart';
import 'package:xml/xml.dart';

import 'legacy_workbook.dart';

enum SheetSource { csv, wechat, alipay }

enum ImportField {
  date,
  amount,
  kind,
  memo,
  id,
  account,
  category,
  currency,
  subcategory,
  tags,
  book,
  destination,
  original,
}

enum ImportIssue {
  missing,
  invalidDate,
  invalidAmount,
  unsupportedKind,
  otherCurrency,
  paymentStatus,
  duplicate,
  deleted,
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
  bool memoSpecified,
  String sourceType,
  String sourceKey,
  String rowKey,
  String? legacyKey,
  String? exportedId,
  String? account,
  String? category,
  String? subcategory,
  String? book,
  String? destination,
  List<String>? tags,
  List<({String category, String? parent, int minor})> splits,
  String? originalId,
  String? reimbursement,
  ExchangeRate? rate,
  Money? destinationAmount,
  ExchangeRate? destinationRate,
  AccountKind accountKind,
  AccountKind destinationKind,
});
typedef ImportParseResult = ({
  List<ParsedLine> entries,
  List<ParsedLine> repeated,
  Map<int, ImportIssue> issues,
});

const maxImportBytes = 24 * 1024 * 1024;

ImportSheet parseCsv(String contents) {
  final text = contents.startsWith('\uFEFF') ? contents.substring(1) : contents;
  final normalized = text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
  if (RegExp(r'[\x00-\x08\x0b\x0e-\x1f]').hasMatch(normalized)) {
    throw const FormatException('Unsupported bill format');
  }
  final sample = const LineSplitter().convert(normalized).take(100);
  final delimiters = [',', ';', '\t']
    ..sort((a, b) {
      int score(String token) => sample.fold(0, (max, line) {
        final count = token.allMatches(line).length;
        return count > max ? count : max;
      });
      return score(b).compareTo(score(a));
    });
  ImportSheet? fallback;
  for (final delimiter in delimiters) {
    try {
      final rows = CsvToListConverter(
        eol: '\n',
        fieldDelimiter: delimiter,
        shouldParseNumbers: false,
        allowInvalid: false,
      ).convert(normalized);
      final sheet = _sheet([
        for (final row in rows) [for (final cell in row) '$cell'],
      ], null);
      final mapping = suggestedMapping(sheet);
      if ([
        ImportField.date,
        ImportField.kind,
        ImportField.amount,
      ].every(mapping.containsKey)) {
        return sheet;
      }
      fallback ??= sheet;
    } on FormatException {
      // Try the next delimiter before rejecting the document.
    }
  }
  return fallback ?? (throw const FormatException('Missing header'));
}

List<ImportSheet> parseXlsSheets(Uint8List bytes) {
  if (bytes.length > maxImportBytes) {
    throw const FormatException('Workbook too large');
  }
  final workbook = readLegacyWorkbook(bytes);
  return _workbookSheets(workbook.sheets, workbook.epoch);
}

List<ImportSheet> _workbookSheets(
  Iterable<List<List<String>>> tables,
  int epoch,
) {
  final sheets = [
    for (final table in tables)
      if (table.any(
        (row) => row.where((cell) => cell.trim().isNotEmpty).length >= 3,
      ))
        _sheet(table, epoch),
  ];
  if (sheets.isEmpty) throw const FormatException('Missing header');
  return sheets;
}

ImportSheet parseXlsx(Uint8List bytes) => parseXlsxSheets(bytes).first;

List<ImportSheet> parseXlsxSheets(Uint8List bytes) {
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
    if (file.flags & 1 != 0) throw const FormatException('Encrypted workbook');
    file.verify = true;
    file.throwOnError = true;
    final content = utf8.decode(file.getStream().toUint8List());
    if (content.contains('<!DOCTYPE') || content.contains('<!ENTITY')) {
      throw const FormatException('Unsafe XML');
    }
    return XmlDocument.parse(content);
  }

  if (!headers.containsKey('xl/workbook.xml')) {
    throw const FormatException('Unsupported bill format');
  }
  final workbook = read('xl/workbook.xml');
  final relations = read('xl/_rels/workbook.xml.rels')
      .findAllElements('Relationship');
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
  final tables = <List<List<String>>>[];
  var totalRows = 0;
  var totalCells = 0;
  for (final sheet in workbook.findAllElements('sheet')) {
    if (tables.length >= 64) throw const FormatException('Too many worksheets');
    final id = sheet.attributes
        .firstWhere((item) => item.name.local == 'id')
        .value;
    final relation = relations.firstWhere(
      (item) => item.getAttribute('Id') == id,
    );
    final target = relation.getAttribute('Target')!;
    final path = target.startsWith('/') ? target.substring(1) : 'xl/$target';
    if (!RegExp(r'^xl/worksheets/[a-zA-Z0-9_-]+\.xml$').hasMatch(path)) {
      throw const FormatException('Unsupported worksheet path');
    }
    final rows = <List<String>>[];
    for (final row in read(path).findAllElements('row')) {
      if (++totalRows > 100100) throw const FormatException('Too many rows');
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
          if (++totalCells > 2000000) {
            throw const FormatException('Workbook too large');
          }
          values.add('');
        }
        if (cell.getElement('f') != null) {
          values[index] = '�';
          continue;
        }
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
    tables.add(rows);
  }
  return _workbookSheets(tables, mode == '1' || mode == 'true' ? 1904 : 1900);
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
  final recognized = rows.take(100).toList().indexWhere((row) {
    final fields = _mapHeader(row.map(_trim).toList());
    return [
      ImportField.date,
      ImportField.amount,
      ImportField.kind,
    ].every(fields.containsKey);
  });
  final index = recognized >= 0
      ? recognized
      : rows.indexWhere(
          (row) => row.where((value) => value.trim().isNotEmpty).length >= 3,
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

Map<ImportField, int> suggestedMapping(ImportSheet sheet) =>
    _mapHeader(sheet.header);

Map<ImportField, int> _mapHeader(List<String> header) {
  final names = <ImportField, List<String>>{
    ImportField.date: [
      'occurred_at',
      'date',
      '交易时间',
      '日期',
      '时间',
      '记账时间',
      '交易日期',
      '入账日期',
    ],
    ImportField.amount: ['amount', '金额', '金额(元)'],
    ImportField.kind: ['kind', 'type', '收/支', '类型', '收支类型', '收支方向', '借贷标志'],
    ImportField.memo: ['memo', 'note', '备注', '商品', '商品说明', '摘要', '商户'],
    ImportField.id: ['id', 'entry_id', '交易单号', '交易订单号', '交易编号', '流水号'],
    ImportField.account: ['account', '账户', '支付方式', '收/付款方式'],
    ImportField.category: ['category', '分类', '类别', '一级分类'],
    ImportField.currency: ['currency', '币种'],
    ImportField.subcategory: ['subcategory', '二级分类', '子分类'],
    ImportField.tags: ['tags', '标签'],
    ImportField.book: ['book', '账本', '账簿'],
    ImportField.destination: ['to_account', '转入账户', '目标账户'],
    ImportField.original: ['original_id', '原账单编号'],
  };
  return {
    for (final (index, name) in header.indexed)
      for (final field in names.entries)
        if (field.value.any((item) => item == name.toLowerCase()))
          field.key: index,
  };
}

ImportParseResult parseEntries(
  ImportSheet sheet,
  Map<ImportField, int> mapping,
  Currency currency, {
  Map<int, Map<ImportField, String>> corrections = const {},
}) {
  final seen = <String>{};
  final repeated = <ParsedLine>[];
  final digest = sha256.convert(
    utf8.encode(
      jsonEncode([sheet.header, for (final line in sheet.lines) line.cells]),
    ),
  );
  final entries = <ParsedLine>[];
  final issues = <int, ImportIssue>{};
  final exported = sheet.header.contains('accounting_csv_v1');
  for (final line in sheet.lines) {
    String at(int? i) => i != null && i >= 0 && i < line.cells.length
        ? _trim(line.cells[i])
        : '';
    final corrected = corrections[line.row];
    String field(ImportField f) => corrected?[f]?.trim() ?? at(mapping[f]);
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
        (provider && key.isEmpty && corrected == null)) {
      issues[line.row] = ImportIssue.missing;
      continue;
    }
    final nativeKind = exported
        ? TransactionKind.values.asNameMap()[direction]
        : null;
    final kind =
        nativeKind ??
        switch (direction.toLowerCase()) {
          '支出' ||
          '消费' ||
          '手续费' ||
          '借' ||
          'debit' ||
          'expense' => TransactionKind.expense,
          '收入' || '贷' || 'credit' || 'income' => TransactionKind.income,
          '转账' || 'transfer' => TransactionKind.transfer,
          '退款' || 'refund' => TransactionKind.refund,
          _ => null,
        };
    final business = named(
      sheet.source == SheetSource.wechat ? '交易类型' : '交易分类',
    );
    if (kind == null ||
        (provider &&
            corrected?[ImportField.kind] == null &&
            RegExp('退款|退回|退还|转账|提现|充值|还款|还贷|借入|借出|理财转').hasMatch(business))) {
      issues[line.row] = ImportIssue.unsupportedKind;
      continue;
    }
    if (exported &&
        (kind == TransactionKind.opening ||
            kind == TransactionKind.adjustment) &&
        named('account_kind').isEmpty &&
        corrected?[ImportField.amount] == null) {
      // Early exports discarded the sign of opening balances and adjustments.
      issues[line.row] = ImportIssue.unsupportedKind;
      continue;
    }
    final status = named(sheet.source == SheetSource.wechat ? '当前状态' : '交易状态');
    if (provider &&
        corrected?[ImportField.kind] == null &&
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
    final nativeCurrency = exported
        ? int.tryParse(named('currency_scale'))
        : null;
    final bookCurrency = exported ? named('book_currency').toUpperCase() : '';
    if ((provider && currency.code != 'CNY') ||
        (bookCurrency.isNotEmpty && bookCurrency != currency.code) ||
        (nativeCurrency == null && code.isNotEmpty && code != currency.code)) {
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
      final normalized = _normalizeAmount(amount);
      final expanded = normalized.startsWith('(') && normalized.endsWith(')')
          ? '-${normalized.substring(1, normalized.length - 1)}'
          : normalized;
      final symbol = RegExp(
        r'^([+-]?)\s*(CNY|RMB|[¥$€£])\s*',
        caseSensitive: false,
      ).firstMatch(expanded);
      final amountCurrency = nativeCurrency == null
          ? currency
          : Currency(code, nativeCurrency);
      final currencies = switch (symbol?[2]?.toUpperCase()) {
        'CNY' || 'RMB' => const {'CNY'},
        '¥' => const {'CNY', 'JPY'},
        '€' => const {'EUR'},
        '£' => const {'GBP'},
        r'$' when code.isNotEmpty => const {
          'USD',
          'CAD',
          'AUD',
          'NZD',
          'HKD',
          'SGD',
          'TWD',
        },
        r'$' => const {'USD'},
        _ => null,
      };
      if ((currencies != null && !currencies.contains(amountCurrency.code)) ||
          (expanded.endsWith('元') && amountCurrency.code != 'CNY')) {
        issues[line.row] = ImportIssue.otherCurrency;
        continue;
      }
      final signed =
          (symbol == null
                  ? expanded
                  : '${symbol[1]}${expanded.substring(symbol.end)}')
              .replaceFirst(RegExp(r'\s*元$'), '');
      final value = RegExp(r'^[+-]?\d{1,3}(,\d{3})+(\.\d+)?$').hasMatch(signed)
          ? signed.replaceAll(',', '')
          : signed.replaceFirst(RegExp(r'^\+'), '');
      money = Money.parse(amountCurrency, value);
      final balance =
          kind == TransactionKind.opening || kind == TransactionKind.adjustment;
      if (money.minor == 0 ||
          (kind == TransactionKind.expense && signed.startsWith('+')) ||
          (money.minor < 0 &&
              (kind == TransactionKind.income ||
                  (provider && kind == TransactionKind.expense)))) {
        throw const FormatException();
      }
      if (money.minor < 0 && !balance) {
        money = Money(amountCurrency, -money.minor);
      }
    } on FormatException {
      issues[line.row] = ImportIssue.invalidAmount;
      continue;
    } on RangeError {
      issues[line.row] = ImportIssue.invalidAmount;
      continue;
    } on ArgumentError {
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
    var memo = provider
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
    final scoped = (provider || exported) && key.isNotEmpty;
    final token = sha256
        .convert(utf8.encode(scoped ? 'id:$key' : 'file:$digest:${line.row}'))
        .toString();
    final legacy = scoped
        ? null
        : sha256
              .convert(
                utf8.encode(key.isEmpty ? 'values:$fingerprint' : 'id:$key'),
              )
              .toString();
    final splits = <({String category, String? parent, int minor})>[];
    List<String>? tags;
    Money? destinationAmount;
    ExchangeRate? rate;
    ExchangeRate? destinationRate;
    try {
      ExchangeRate? readRate(String prefix) {
        final numerator = named('${prefix}rate_numerator');
        final denominator = named('${prefix}rate_denominator');
        if (numerator.isEmpty && denominator.isEmpty) return null;
        if (numerator.length > 80 || denominator.length > 80) {
          throw const FormatException('Invalid rate');
        }
        return ExchangeRate(BigInt.parse(numerator), BigInt.parse(denominator));
      }

      if (exported) {
        if (corrected?[ImportField.memo] == null &&
            named('memo_json').isNotEmpty) {
          memo = (jsonDecode(named('memo_json')) as String?) ?? '';
        }
        rate = readRate('');
        destinationRate = readRate('to_');
        final destinationCurrency = named('to_currency');
        if (destinationCurrency.isNotEmpty) {
          destinationAmount = Money.parse(
            Currency(destinationCurrency, int.parse(named('to_scale'))),
            named('to_amount'),
          );
        }
      }
      final splitText = named('splits_minor_json');
      if (exported && splitText.isNotEmpty) {
        final values = jsonDecode(splitText) as List<dynamic>;
        for (final value in values.cast<Map<String, dynamic>>()) {
          final minor = int.parse(value['minor'] as String);
          if (minor <= 0) throw const FormatException('Invalid split');
          splits.add((
            category: value['category'] as String,
            parent: value['parent'] as String?,
            minor: minor,
          ));
        }
        if (splits.isNotEmpty &&
            splits.fold(
                  BigInt.zero,
                  (sum, split) => sum + BigInt.from(split.minor),
                ) !=
                BigInt.from(money.minor)) {
          throw const FormatException('Splits do not equal the amount');
        }
      }
      if (exported && named('tags_json').isNotEmpty) {
        tags = List<String>.from(
          jsonDecode(named('tags_json')) as List<dynamic>,
        );
      } else if (mapping[ImportField.tags] != null) {
        tags = field(ImportField.tags)
            .split(RegExp(r'[,，;；|、]'))
            .map((tag) => tag.trim())
            .where((tag) => tag.isNotEmpty)
            .toList();
      }
    } on FormatException {
      issues[line.row] = ImportIssue.invalidAmount;
      continue;
    } on TypeError {
      issues[line.row] = ImportIssue.missing;
      continue;
    } on ArgumentError {
      issues[line.row] = ImportIssue.invalidAmount;
      continue;
    }
    final reimbursement = exported ? _nonEmpty(named('reimbursement')) : null;
    if (reimbursement != null &&
        !((reimbursement == 'claim' && kind == TransactionKind.expense) ||
            (reimbursement == 'receipt' && kind == TransactionKind.refund))) {
      issues[line.row] = ImportIssue.unsupportedKind;
      continue;
    }
    final item = (
      row: line.row,
      date: date,
      money: money,
      kind: kind,
      memo: memo,
      memoSpecified:
          exported ||
          mapping.containsKey(ImportField.memo) ||
          corrected?.containsKey(ImportField.memo) == true ||
          memo.isNotEmpty,
      sourceType: reimbursement == 'receipt' ? 'reimbursement' : type,
      sourceKey: token,
      rowKey: sha256.convert(utf8.encode('row:$digest:${line.row}')).toString(),
      legacyKey: legacy,
      exportedId: exported && key.isNotEmpty ? key : null,
      account: _nonEmpty(unescape(field(ImportField.account))),
      category: _nonEmpty(unescape(field(ImportField.category))),
      subcategory: _nonEmpty(unescape(field(ImportField.subcategory))),
      book: _nonEmpty(unescape(field(ImportField.book))),
      destination: _nonEmpty(unescape(field(ImportField.destination))),
      tags: tags,
      splits: splits,
      originalId: _nonEmpty(field(ImportField.original)),
      reimbursement: reimbursement,
      rate: rate,
      destinationAmount: destinationAmount,
      destinationRate: destinationRate,
      accountKind:
          AccountKind.values.asNameMap()[named('account_kind')] ??
          AccountKind.asset,
      destinationKind:
          AccountKind.values.asNameMap()[named('to_kind')] ?? AccountKind.asset,
    );
    if (seen.add(token)) {
      entries.add(item);
    } else {
      issues[line.row] = ImportIssue.duplicate;
      repeated.add(item);
    }
  }
  return (entries: entries, repeated: repeated, issues: issues);
}

String _normalizeAmount(String text) => String.fromCharCodes(
  text.runes.map(
    (rune) => switch (rune) {
      >= 0xff01 && <= 0xff5e => rune - 0xfee0,
      0x2212 => 0x2d,
      0xffe5 => 0xa5,
      0xa0 || 0x202f => 0x20,
      _ => rune,
    },
  ),
).trim();

String? _nonEmpty(String value) => value.isEmpty ? null : value;

DateTime? _parseDate(String text, int? xlsxEpoch, {required bool chinaTime}) {
  final number = RegExp(r'^(\d{1,6})(?:\.(\d+))?$').firstMatch(text);
  if (number != null && xlsxEpoch != null) {
    final digits = number[2] ?? '';
    if (digits.length > 32) return null;
    final fraction = digits.isEmpty ? BigInt.zero : BigInt.parse(digits);
    final scale = BigInt.from(10).pow(digits.length);
    final ms =
        ((fraction * BigInt.from(86400000) + scale ~/ BigInt.two) ~/ scale)
            .toInt();
    final days = int.parse(number[1]!);
    if (days > 100000 || (xlsxEpoch == 1900 && days == 60)) return null;
    final base = xlsxEpoch == 1904
        ? DateTime.utc(1904)
        : DateTime.utc(1899, 12, days < 60 ? 31 : 30);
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
    r'^(\d{4})[-/年](\d{1,2})[-/月](\d{1,2})日?(?:[T ]+(\d{1,2}):(\d{2})(?::(\d{2})(?:\.(\d{1,6}))?)?(Z|[+-]\d{2}:\d{2})?)?$',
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
    RegExp(r'^(?:[\t\r\n]|[\s\uFEFF]*[=+\-@])').hasMatch(value)
    ? "'$value"
    : value;
