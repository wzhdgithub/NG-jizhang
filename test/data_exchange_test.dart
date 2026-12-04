import 'dart:convert';
import 'dart:typed_data';

import 'package:accounting/core/database/ledger_database.dart';
import 'package:accounting/features/import_export/application/data_exchange.dart';
import 'package:accounting/features/import_export/domain/import_sheet.dart';
import 'package:accounting/features/ledger/data/drift_ledger_repository.dart';
import 'package:accounting/features/ledger/domain/ledger.dart';
import 'package:archive/archive.dart';
import 'package:csv/csv.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/ledger_fixture.dart';

const wechatHeader = '交易时间,交易类型,交易对方,商品,收/支,金额(元),支付方式,当前状态,交易单号,商户单号,备注';
const alipayHeader =
    '交易时间,交易分类,交易对方,对方账号,商品说明,收/支,金额,收/付款方式,交易状态,交易订单号,商家订单号,备注';

void main() {
  test('duplicates can overwrite in place, remain separate, or roll back on cancellation', () async {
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
    Future<ImportPreview> preview(String value) {
      final sheet = parseCsv(
        [
          wechatHeader,
          '2026-11-28 11:48:35,商户消费,QA shop,,支出,$value,,支付成功,000000QA001,,',
        ].join('\n'),
      );
      return repo.prepareImport(
        book,
        parseEntries(sheet, suggestedMapping(sheet), fixture.book.currency),
        choice,
      );
    }

    expect((await repo.commitImport(await preview('10.00'))).imported, 1);
    final id = (await repo.list(book)).single.cursor.id;
    final entry = (await repo.find(id))!;
    final overwrite = await repo.commitImport(
      await preview('12.00'),
      strategy: ImportStrategy.overwrite,
    );
    expect(overwrite.overwritten, 1);
    expect((await repo.find(id))!.version, isNot(entry.version));
    final edited = (await repo.find(id))!;
    expect(edited.plan.postings.first.minor, -1200);
    expect(
      (await repo.commitImport(
        await preview('12.00'),
        strategy: ImportStrategy.overwrite,
      )).overwritten,
      0,
    );
    expect((await repo.find(id))!.version, edited.version);
    var canceled = false;
    await expectLater(
      repo.commitImport(
        await preview('15.00'),
        strategy: ImportStrategy.keepBoth,
        canceled: () => canceled,
        progress: (_, _) => canceled = true,
      ),
      throwsA(isA<ImportCanceled>()),
    );
    expect(await repo.list(book), hasLength(1));
    expect(
      (await repo.commitImport(
        await preview('15.00'),
        strategy: ImportStrategy.keepBoth,
      )).imported,
      1,
    );
    expect(
      (await repo.commitImport(
        await preview('15.00'),
        strategy: ImportStrategy.keepBoth,
      )).imported,
      0,
    );
    await repo.delete(id, expectedVersion: edited.version);
    expect((await preview('12.00')).issues.values, [ImportIssue.deleted]);
    expect(
      (await repo.commitImport(
        await preview('12.00'),
        strategy: ImportStrategy.overwrite,
      )).overwritten,
      1,
    );
    expect((await repo.find(id))!.deletedAt, isNull);
    expect((await repo.balance(fixture.cash.id)).minor, BigInt.from(-2700));
    expect(await repo.checkIntegrity(), isEmpty);
  });

  test(
    'native XLSX round trip preserves splits, tags, transfer and reimbursement',
    () async {
      final source = LedgerDatabase(NativeDatabase.memory());
      final copy = LedgerDatabase(NativeDatabase.memory());
      addTearDown(source.close);
      addTearDown(copy.close);
      final fixture = await LedgerFixture.create(source);
      final repo = fixture.repo;
      final entry = await repo.post(
        bookId: fixture.book.id,
        draft: CashFlow.expense(LedgerFixture.amount(fixture.cash, 1000), [
          LedgerFixture.split(fixture.food, 700),
          LedgerFixture.split(fixture.travel, 300),
        ]),
        occurredAt: LedgerFixture.at,
        memo: '  =合成 & <账单>  ',
      );
      final tag = await repo.saveTag(fixture.book.id, '合成标签');
      final tagged = await repo.setEntryTags(
        (id: entry.id, version: entry.version),
        {tag.id},
      );
      await repo.markReimbursement(tagged);
      await repo.recordReimbursement(
        id: entry.id,
        attempt: 'synthetic-receipt',
        receivingAccount: fixture.card.id,
        minor: 200,
        occurredAt: LedgerFixture.at,
      );
      await fixture.post(
        Transfer(
          from: LedgerFixture.amount(fixture.cash, 500),
          to: LedgerFixture.amount(fixture.card, 500),
        ),
      );
      final rows = await repo.csvExportRows(fixture.book.id);
      final sheet = parseXlsx(Uint8List.fromList(encodeLedgerWorkbook(rows)));
      final parsed = parseEntries(
        sheet,
        suggestedMapping(sheet),
        fixture.book.currency,
      );
      expect(parsed.issues, isEmpty);
      final receiver = await LedgerFixture.create(copy);
      final received = receiver.repo;
      final book = receiver.book.id;
      final preview = await received.prepareImport(book, parsed, (
        account: receiver.cash.id,
        expense: receiver.food.id,
        income: receiver.salary.id,
      ));
      final result = await received.commitImport(preview, createMissing: true);
      expect(result.failures, isEmpty);
      expect(result.imported, 3);
      final entries = await received.list(book);
      final payment = (await received.find(
        entries
            .singleWhere((row) => row.kind == TransactionKind.expense)
            .cursor
            .id,
      ))!;
      final refund = (await received.find(
        entries
            .singleWhere((row) => row.kind == TransactionKind.refund)
            .cursor
            .id,
      ))!;
      expect(refund.plan.originalId, payment.id);
      expect(refund.plan.postings.first.accountId, receiver.card.id);
      expect((await received.reimbursement(payment.id))!.paidMinor, 200);
      expect(payment.plan.allocations.map((item) => item.minor).toSet(), {
        700,
        300,
      });
      expect(payment.memo, entry.memo);
      expect((await received.tagsForEntry(payment.id)).single.name, tag.name);
      expect(await received.totals(book), await repo.totals(fixture.book.id));
      expect(
        (await received.balance(receiver.cash.id)).minor,
        (await repo.balance(fixture.cash.id)).minor,
      );
      expect(await received.checkIntegrity(), isEmpty);
    },
  );

  test('personal payment formats keep long order IDs and exclude a refund and unsettled rows', () {
    final csv = [
      '\uFEFF微信支付账单流水文件',
      wechatHeader,
      '2026-11-28 11:48:35,商户消费,QA merchant,"测试商品,含逗号",支出,￥18.25,零钱,支付成功,00000782871231473201708,QA-1,',
      '2026-11-28 11:48:40,商户退款,QA shop,,收入,¥1.00,零钱,已退款,00000782871231473201709,QA-2,',
      '2026-11-28 11:50:00,商户消费,QA shop,,支出,¥20,零钱,支付成功,00000782871231473201708,QA-1,',
    ].join('\n');
    final wechat = parseCsv('$csv\r\n');
    expect(wechat.source, SheetSource.wechat);
    final out = parseEntries(
      wechat,
      suggestedMapping(wechat),
      LedgerFixture.cny,
    );
    expect(out.entries.single.money.minor, 1825);
    expect(out.entries.single.date, DateTime.utc(2026, 11, 28, 3, 48, 35));
    expect(out.entries.single.memo, contains('测试商品,含逗号'));
    expect(out.issues, {
      4: ImportIssue.unsupportedKind,
      5: ImportIssue.duplicate,
    });

    final alipay = parseCsv(
      [
        '支付宝个人账单',
        alipayHeader,
        '2026-11-29 10:25:01,餐饮美食,QA merchant,,测试,支出,9.25,余额,交易成功,10000002388656771122310,QA-a,',
        '2026-11-29 10:26:01,餐饮美食,QA merchant,,测试,支出,9.25,余额,交易关闭,10000002388656771122311,QA-b,',
      ].join('\n'),
    );
    expect(alipay.source, SheetSource.alipay);
    final result = parseEntries(
      alipay,
      suggestedMapping(alipay),
      LedgerFixture.cny,
    );
    expect(result.entries.single.money.minor, 925);
    expect(result.issues.values.single, ImportIssue.paymentStatus);
  });

  test('personal WeChat XLSX reads shared or inline text and preserves order strings', () {
    final archive = Archive();
    void add(String path, String data) {
      final content = utf8.encode(data);
      archive.addFile(ArchiveFile(path, content.length, content));
    }

    add(
      'xl/workbook.xml',
      '<workbook xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"><sheets><sheet name="QA Test" sheetId="1" r:id="rId1"/></sheets></workbook>',
    );
    add(
      'xl/_rels/workbook.xml.rels',
      '<Relationships><Relationship Id="rId1" Target="worksheets/sheet1.xml"/></Relationships>',
    );
    add(
      'xl/sharedStrings.xml',
      '<sst><si><t>QA synthetic merchant</t></si></sst>',
    );
    final header = wechatHeader.split(',');
    final record = [
      '2026-11-28 11:48:35',
      '商户消费',
      '',
      'Synthetic receipt',
      '支出',
      '18.25',
      '零钱',
      '支付成功',
      '000000123455678912345',
      'QA-1',
      '',
    ];
    String row(int row, List<String> values) {
      final cells = StringBuffer();
      for (final (index, value) in values.indexed) {
        final ref = '${String.fromCharCode(65 + index)}$row';
        if (row == 2 && index == 2) {
          cells.write('<c r="$ref" t="s"><v>0</v></c>');
        } else {
          cells.write('<c r="$ref" t="inlineStr"><is><t>$value</t></is></c>');
        }
      }
      return '<row r="$row">$cells</row>';
    }

    add(
      'xl/worksheets/sheet1.xml',
      '<worksheet><sheetData>${row(1, header)}${row(2, record)}</sheetData></worksheet>',
    );
    final xlsx = parseXlsx(Uint8List.fromList(ZipEncoder().encode(archive)));
    expect(xlsx.source, SheetSource.wechat);
    final parsed = parseEntries(
      xlsx,
      suggestedMapping(xlsx),
      LedgerFixture.cny,
    );
    expect(parsed.entries.single.money.minor, 1825);
    expect(parsed.entries.single.memo, contains('QA synthetic merchant'));
    expect(parsed.issues, isEmpty);
  });

  test('import writes balanced entries once, skips duplicate export IDs and escapes formulas', () async {
    final db = LedgerDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final fixture = await LedgerFixture.create(db);
    final book = fixture.book.id;
    final sheet = parseCsv(
      'When,Value,Direction,Title\n2026-11-28 11:48:35,10.00,支出,"=1+2"\n2026-11-29 11:50:00,20,收入,QA salary\n2026-02-30 11:55:00,30,收入,invalid date',
    );
    final parsed = parseEntries(sheet, {
      ImportField.date: 0,
      ImportField.amount: 1,
      ImportField.kind: 2,
      ImportField.memo: 3,
    }, fixture.book.currency);
    expect(parsed.issues.values.single, ImportIssue.invalidDate);
    final choice = (
      account: fixture.cash.id,
      expense: fixture.food.id,
      income: fixture.salary.id,
    );
    final repo = fixture.repo;
    final plan = await repo.prepareImport(book, parsed, choice);

    final outcome = await Future.wait([
      repo.commitImport(plan),
      repo.commitImport(plan),
    ]);
    expect(outcome.map((result) => result.imported), [2, 0]);
    expect((await repo.totals(book)).expense.toInt(), 1000);
    expect((await repo.totals(book)).income.toInt(), 2000);
    final csv = const ListToCsvConverter().convert(
      await repo.csvExportRows(book),
    );
    expect(csv, contains("'=1+2"));
    final exported = parseCsv(csv);
    final mapped = parseEntries(
      exported,
      suggestedMapping(exported),
      fixture.book.currency,
    );
    expect(mapped.entries.first.memo, '=1+2');
    final duplicate = await repo.prepareImport(book, mapped, choice);
    expect(duplicate.issues.values, everyElement(ImportIssue.duplicate));
    expect(await repo.checkIntegrity(), isEmpty);
  });
}
