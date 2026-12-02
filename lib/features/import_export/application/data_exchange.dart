import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:accounting/core/money/money.dart';
import 'package:accounting/features/backup/application/backup_actions.dart';
import 'package:accounting/features/import_export/domain/import_sheet.dart';
import 'package:accounting/features/ledger/data/drift_ledger_repository.dart';
import 'package:csv/csv.dart';

Future<ImportSheet?> chooseImportSheet() async {
  final file = await openLedgerDocument(maxImportBytes);
  if (file == null) return null;
  try {
    final bytes = await file.readAsBytes();
    if (bytes.length >= 4 && bytes[0] == 0x50 && bytes[1] == 0x4b) {
      return await Isolate.run(() => parseXlsx(bytes));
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
    return await Isolate.run(() => parseCsv(contents));
  } finally {
    await file.delete();
  }
}

Future<ImportPreview> prepareExchange(
  DriftLedgerRepository repository,
  String bookId,
  Currency currency,
  ImportSheet sheet,
  Map<ImportField, int> mapping,
  ImportChoice choice,
) async {
  final fields = [
    mapping[ImportField.date],
    mapping[ImportField.amount],
    mapping[ImportField.kind],
  ];
  if (fields.contains(null) || fields.toSet().length != 3) {
    throw const FormatException('Required columns');
  }
  final parsed = await Isolate.run(
    () => parseEntries(sheet, mapping, currency),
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
