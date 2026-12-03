import 'dart:io';

import 'package:accounting/core/database/ledger_database.dart';
import 'package:accounting/features/import_export/application/data_exchange.dart';
import 'package:accounting/features/import_export/domain/import_sheet.dart';
import 'package:accounting/features/ledger/data/drift_ledger_repository.dart';
import 'package:accounting/features/ledger/domain/ledger.dart';
import 'package:csv/csv.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/ledger_fixture.dart';

void main() {
  final path = Platform.environment['ACCOUNTING_PRIVATE_BILL'];
  test('private bill parses and posts to an isolated ledger', () async {
    final sheets = await readImportDocument(File(path!));
    final db = LedgerDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final fixture = await LedgerFixture.create(db);
    final repo = fixture.repo;
    final choice = (
      account: fixture.cash.id,
      expense: fixture.food.id,
      income: fixture.salary.id,
    );
    var count = 0;
    var expense = BigInt.zero;
    final balances = <String, BigInt>{};
    final paths = <(String, String)>{};
    for (final sheet in sheets) {
      final parsed = parseEntries(
        sheet,
        suggestedMapping(sheet),
        fixture.book.currency,
      );
      expect(
        parsed.issues.map((row, error) => MapEntry(row, error.name)),
        isEmpty,
      );
      final preview = await repo.prepareImport(fixture.book.id, parsed, choice);
      final result = await repo.commitImport(preview, createMissing: true);
      expect(result.failures, isEmpty);
      expect(result.imported, sheet.lines.length);
      count += result.imported;
      for (final line in parsed.entries) {
        final sum = BigInt.from(line.money.minor);
        expense += sum;
        final account = line.account ?? fixture.cash.name;
        balances.update(account, (value) => value - sum, ifAbsent: () => -sum);
        if ((line.category, line.subcategory) case (
          final String root,
          final String child,
        )) {
          paths.add((root, child));
        }
      }
      final repeat = await repo.prepareImport(fixture.book.id, parsed, choice);
      expect((await repo.commitImport(repeat)).imported, 0);
    }
    expect(
      count,
      int.parse(Platform.environment['ACCOUNTING_PRIVATE_BILL_ROWS']!),
    );
    if (Platform.environment['ACCOUNTING_PRIVATE_BILL_MINOR']
        case final amount?) {
      expect(
        expense == BigInt.parse(amount),
        isTrue,
        reason: 'Independent source total',
      );
    }
    expect((await repo.totals(fixture.book.id)).expense, expense);
    final catalog = await repo.catalogForBook(fixture.book.id);
    for (final account in catalog.accounts) {
      expect(
        (await repo.balance(account.id)).minor ==
            (balances[account.name] ?? BigInt.zero),
        isTrue,
      );
    }
    final actualPaths = {
      for (final category in catalog.categoryProfiles.values)
        if (catalog.categories[category.parentId] case final parent?)
          (parent.name, category.category.name),
    };
    expect(actualPaths.containsAll(paths), isTrue);
    expect(await repo.checkIntegrity(), isEmpty);
  }, skip: path == null);

  final reportPath = Platform.environment['ACCOUNTING_PRIVATE_ISSUE_REPORT'];
  test('private issue report drives a synthetic conflict replay', () async {
    final report = (await File(
      reportPath!,
    ).readAsString()).replaceFirst('\uFEFF', '').replaceAll('\r\n', '\n');
    final rows = const CsvToListConverter(
      eol: '\n',
      shouldParseNumbers: false,
    ).convert(report);
    expect(rows.first, ['row', 'reason']);
    final groups = <String, List<int>>{};
    for (final row in rows.skip(1).where((row) => row.length == 2)) {
      groups
          .putIfAbsent(row[1] as String, () => [])
          .add(int.parse(row[0] as String));
    }
    final repeats = groups.values
        .singleWhere((rows) => rows.length == 6)
        .toSet();
    final special = groups.values
        .singleWhere((rows) => rows.length == 1)
        .single;
    final db = LedgerDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final fixture = await LedgerFixture.create(db);
    final repo = fixture.repo;
    final book = fixture.book.id;
    final choice = (
      account: fixture.cash.id,
      expense: fixture.food.id,
      income: fixture.salary.id,
    );
    List<String> row(int index, int amount, {bool transfer = false}) => [
      '2026-01-01 10:00:00',
      transfer ? '转账' : '商户消费',
      'Synthetic QA',
      '',
      transfer ? '转账' : '支出',
      '$amount',
      fixture.cash.name,
      '支付成功',
      'QA-REPLAY-$index',
      '',
      '',
    ];
    const header = [
      '交易时间',
      '交易类型',
      '交易对方',
      '商品',
      '收/支',
      '金额(元)',
      '支付方式',
      '当前状态',
      '交易单号',
      '商户单号',
      '备注',
    ];
    Future<ImportPreview> preview(
      List<List<String>> data, {
      Map<int, Map<ImportField, String>> corrections = const {},
    }) {
      final sheet = parseCsv(
        const ListToCsvConverter().convert([header, ...data]),
      );
      return repo.prepareImport(
        book,
        parseEntries(
          sheet,
          suggestedMapping(sheet),
          fixture.book.currency,
          corrections: corrections,
        ),
        choice,
      );
    }

    final baseline = await repo.commitImport(
      await preview([for (final index in repeats) row(index, 10)]),
    );
    expect(baseline.imported, 6);
    final ids = (await repo.list(book)).map((row) => row.cursor.id).toSet();
    final incoming = [
      for (
        var index = 2;
        index <= repeats.followedBy([special]).reduce((a, b) => a > b ? a : b);
        index++
      )
        if (index == special)
          row(index, 5, transfer: true)
        else if (repeats.contains(index))
          row(index, 12)
        else
          List<String>.filled(header.length, ''),
    ];
    final unresolved = await preview(incoming);
    expect(
      unresolved.issues.entries
          .where((row) => row.value == ImportIssue.duplicate)
          .map((row) => row.key)
          .toSet(),
      repeats,
    );
    expect(unresolved.issues[special], ImportIssue.unsupportedKind);
    final repaired = await preview(
      incoming,
      corrections: {
        special: {
          ImportField.kind: '转账',
          ImportField.destination: fixture.card.name,
        },
      },
    );
    final result = await repo.commitImport(
      repaired,
      strategy: ImportStrategy.overwrite,
    );
    expect(result.failures, isEmpty);
    expect(result.overwritten, 6);
    expect(result.imported, 1);
    final finalRows = await repo.list(book);
    expect(
      finalRows
          .where((row) => row.kind == TransactionKind.expense)
          .map((row) => row.cursor.id)
          .toSet(),
      ids,
    );
    expect(
      finalRows.where((row) => row.kind == TransactionKind.transfer),
      hasLength(1),
    );
    expect(await repo.checkIntegrity(), isEmpty);
  }, skip: reportPath == null);
}
