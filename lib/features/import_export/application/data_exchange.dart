import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:accounting/core/money/money.dart';
import 'package:accounting/features/backup/application/backup_actions.dart';
import 'package:accounting/features/import_export/domain/import_sheet.dart';
import 'package:accounting/features/import_export/domain/legacy_workbook.dart';
import 'package:accounting/features/ledger/data/drift_ledger_repository.dart';
import 'package:archive/archive.dart';
import 'package:csv/csv.dart';
import 'package:xml/xml.dart';

typedef ImportDocument = ({String? name, int bytes, List<ImportSheet> sheets});

Future<ImportDocument?> chooseImportSheet() async {
  final selected = await documentsChannel.invokeMapMethod<String, Object?>(
    'openNamed',
    {'max': maxImportBytes},
  );
  if (selected == null) return null;
  final file = File(selected['path'] as String);
  try {
    return (
      name: selected['name'] as String?,
      bytes: selected['bytes'] as int,
      sheets: await readImportDocument(file),
    );
  } finally {
    await file.delete();
  }
}

Future<List<ImportSheet>> readImportDocument(File file) async {
  if (await file.length() > maxImportBytes) {
    throw const FormatException('Workbook too large');
  }
  final bytes = await file.readAsBytes();
  if (isCompoundWorkbook(bytes)) {
    return Isolate.run(() => parseXlsSheets(bytes));
  }
  if (bytes.length >= 4 &&
      bytes[0] == 0x50 &&
      bytes[1] == 0x4b &&
      bytes[2] == 3 &&
      bytes[3] == 4) {
    return Isolate.run(() => parseXlsxSheets(bytes));
  }
  String text;
  try {
    text = utf8.decode(bytes);
  } on FormatException {
    text = (await documentsChannel.invokeMethod<String>('decodeGb18030', {
      'path': file.path,
    }))!;
  }
  final contents = text;
  return [await Isolate.run(() => parseCsv(contents))];
}

Future<ImportPreview> prepareExchange(
  DriftLedgerRepository repository,
  String bookId,
  Currency currency,
  ImportSheet sheet,
  Map<ImportField, int> mapping,
  ImportChoice choice, {
  Map<int, Map<ImportField, String>> corrections = const {},
}) async {
  final fields = [
    mapping[ImportField.date],
    mapping[ImportField.amount],
    mapping[ImportField.kind],
  ];
  if (fields.contains(null) || fields.toSet().length != 3) {
    throw const FormatException('Required columns');
  }
  final parsed = await Isolate.run(
    () => parseEntries(sheet, mapping, currency, corrections: corrections),
  );
  return repository.prepareImport(bookId, parsed, choice);
}

Future<bool> saveCsvFile(
  Directory directory,
  List<List<String>> rows,
  String name,
) async {
  final staging = await directory.createTemp('export-');
  try {
    final csv = await Isolate.run(
      () => const ListToCsvConverter().convert(rows),
    );
    final file = File.fromUri(staging.uri.resolve('ledger.csv'));
    await file.writeAsString('\uFEFF$csv', flush: true);
    return await saveLedgerDocument(file, name, 'text/csv');
  } finally {
    await staging.delete(recursive: true);
  }
}

Future<bool> saveXlsxFile(
  Directory directory,
  List<List<String>> rows,
  String name,
) async {
  final staging = await directory.createTemp('export-');
  try {
    final bytes = await Isolate.run(() => encodeLedgerWorkbook(rows));
    final file = File.fromUri(staging.uri.resolve('ledger.xlsx'));
    await file.writeAsBytes(bytes, flush: true);
    return await saveLedgerDocument(
      file,
      name,
      'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    );
  } finally {
    await staging.delete(recursive: true);
  }
}

List<int> encodeLedgerWorkbook(List<List<String>> rows) {
  final archive = Archive();
  void add(String path, String xml) {
    final bytes = utf8.encode(xml);
    archive.addFile(ArchiveFile(path, bytes.length, bytes));
  }

  const main = 'http://schemas.openxmlformats.org/spreadsheetml/2006/main';
  const relation =
      'http://schemas.openxmlformats.org/officeDocument/2006/relationships';
  const package =
      'http://schemas.openxmlformats.org/package/2006/relationships';
  add(
    '[Content_Types].xml',
    '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
        '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
        '<Default Extension="xml" ContentType="application/xml"/>'
        '<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>'
        '<Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>'
        '</Types>',
  );
  add(
    '_rels/.rels',
    '<Relationships xmlns="$package">'
        '<Relationship Id="rId1" Type="$relation/officeDocument" Target="xl/workbook.xml"/></Relationships>',
  );
  add(
    'xl/workbook.xml',
    '<workbook xmlns="$main" xmlns:r="$relation">'
        '<sheets><sheet name="Ledger" sheetId="1" r:id="rId1"/></sheets></workbook>',
  );
  add(
    'xl/_rels/workbook.xml.rels',
    '<Relationships xmlns="$package">'
        '<Relationship Id="rId1" Type="$relation/worksheet" Target="worksheets/sheet1.xml"/></Relationships>',
  );
  final xml = StringBuffer('<worksheet xmlns="$main"><sheetData>');
  String column(int index) {
    var value = index + 1;
    var name = '';
    while (value > 0) {
      value--;
      name = String.fromCharCode(65 + value % 26) + name;
      value ~/= 26;
    }
    return name;
  }

  const escape = XmlDefaultEntityMapping({});
  for (final (index, row) in rows.indexed) {
    final number = index + 1;
    xml.write('<row r="$number">');
    for (final (cell, value) in row.indexed) {
      if (value.isEmpty) continue;
      final text = escape.encodeText(value);
      xml.write(
        '<c r="${column(cell)}$number" t="inlineStr"><is><t xml:space="preserve">$text</t></is></c>',
      );
    }
    xml.write('</row>');
  }
  xml.write('</sheetData></worksheet>');
  add('xl/worksheets/sheet1.xml', xml.toString());
  return ZipEncoder().encode(archive);
}
