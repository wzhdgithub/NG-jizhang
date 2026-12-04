import 'dart:io';

import 'package:accounting/core/database/ledger_database.dart';
import 'package:accounting/core/security/backup_envelope.dart';
import 'package:accounting/features/auto_entry/data/capture_inbox.dart';
import 'package:accounting/features/auto_entry/domain/capture_candidate.dart';
import 'package:accounting/features/auto_entry/domain/receipt_text.dart';
import 'package:accounting/features/backup/data/ledger_backups.dart';
import 'package:accounting/features/ledger/data/drift_ledger_repository.dart';
import 'package:accounting/features/ledger/domain/ledger.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';

import 'support/ledger_fixture.dart';

const _receiptKey =
    'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
const _noticeKey =
    'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb';

CaptureCandidate receipt(String text) => parseReceipt(
  fingerprint: _receiptKey,
  text: text,
  capturedAt: DateTime(2026, 12, 1, 15, 20),
);

void main() {
  test('receipt layouts recover merchant labels and keep unanchored relative dates for review', () {
    final date = DateTime(2026, 1, 1, 15, 30);
    final first = parseReceiptImage(
      fingerprint: _receiptKey,
      text:
          '交易详情\n−12.30\n合成面官\n支付成功\n'
          '支付时间 2025年12月31日 13:58:29\n'
          '商户全称 某市合成面馆餐饮有限公司\n'
          '财付通支付科技有限公司\n支付方式 合成银行借记卡(1234)',
      seenAt: date,
    ).single;
    expect(first.merchant, '合成面馆');
    expect(first.account, '合成银行借记卡(1234)');
    expect(first.channel, '微信支付');
    expect(first.candidate.kind, TransactionKind.expense);
    expect(first.candidate.occurredAt, DateTime(2025, 12, 31, 13, 58, 29));
    const notifications =
        '微信支付\n周二 20:01\n合成零售\n使用合成银行借记卡(1234)支付\n¥ 4.00\n'
        '交易详情\n昨天 13:58\nXX 合成面馆\n使用合成银行借记卡(1234)支付\n¥ 12.30';
    final unanchored = parseReceiptImage(
      fingerprint: _noticeKey,
      text: notifications,
      seenAt: date,
    );
    expect(unanchored.map((item) => item.candidate.minor), [400, 1230]);
    expect(unanchored.map((item) => item.merchant), ['合成零售', '合成面馆']);
    expect(
      unanchored.every(
        (item) => item.uncertain && item.candidate.occurredAt == null,
      ),
      isTrue,
    );
    final anchored = parseReceiptImage(
      fingerprint: _noticeKey,
      text: notifications,
      seenAt: date,
      screenshotAt: date,
    );
    expect(anchored.last.candidate.occurredAt, DateTime(2025, 12, 31, 13, 58));
  });

  test(
    'synthetic payment cards keep separate amounts and unresolved clocks',
    () {
      final rows = parseReceiptImage(
        fingerprint: _receiptKey,
        text:
            '支付宝 支付消息\n合成商户甲\n09:42\n付款成功\n¥13.25\n'
            '付款方式 账户余额\n抵扣金额 1.25元\n支付奖励 9积分+19.9元\n'
            '合成商户乙\n13:25\n支付成功\n¥70.00\n'
            '合成商户丙\n提现\n08:32\n提现到账成功\n¥88.67\n提现到 合成银行(3456)',
        seenAt: DateTime(2026, 12, 4),
      );
      expect(rows.map((row) => row.candidate.minor), [1325, 7000, 8867]);
      expect(rows.map((row) => row.candidate.kind), [
        TransactionKind.expense,
        TransactionKind.expense,
        TransactionKind.transfer,
      ]);
      expect(rows.map((row) => row.clock), ['09:42', '13:25', '08:32']);
      expect(rows.every((row) => row.candidate.occurredAt == null), isTrue);
      expect(rows.first.account, '账户余额');
      expect(rows.last.targetAccount, '合成银行(3456)');
      expect(rows.last.account, isNull);
      expect(
        rows.map((row) => row.candidate.fingerprint).toSet(),
        hasLength(3),
      );
    },
  );

  test(
    'synthetic list recognizes signed rows and ignores account balances',
    () {
      final rows = parseReceiptImage(
        fingerprint: _receiptKey,
        text:
            '云闪付 交易明细\n合成超市 -12.30\n2026-12-02 12:10\n'
            '合成退款 +2.30\n2026-12-03 19:01\n余额 +100.00',
        seenAt: DateTime(2026, 12, 4),
      );
      expect(rows.map((row) => row.candidate.minor), [1230, 230]);
      expect(rows.map((row) => row.candidate.kind), [
        TransactionKind.expense,
        TransactionKind.refund,
      ]);
      expect(rows.first.candidate.occurredAt, DateTime(2026, 12, 2, 12, 10));
      expect(rows.last.candidate.occurredAt, DateTime(2026, 12, 3, 19, 1));
    },
  );

  test('explicit status retains a partially recognized card for review', () {
    final rows = parseReceiptImage(
      fingerprint: _receiptKey,
      text:
          '合成网店甲\n08:32\n支付成功\n优惠 ¥2.30\n'
          '合成网店乙\n09:11\n退款成功\n¥8.20',
      seenAt: DateTime(2026, 12, 4),
    );
    expect(rows.map((row) => row.candidate.minor), [null, 820]);
    expect(rows.map((row) => row.clock), ['08:32', '09:11']);
    expect(rows.last.candidate.kind, TransactionKind.refund);
  });

  test('confirmed OCR records learn per-book corrections and post withdrawals as transfers', () async {
    final dir = await Directory.systemTemp.createTemp(
      'synthetic-receipt-correction-',
    );
    final db = LedgerDatabase.open(
      File.fromUri(dir.uri.resolve('ledger.sqlite')),
    );
    try {
      final fixture = await LedgerFixture.create(db);
      final inbox = CaptureInbox(db);
      final matches = parseReceiptImage(
        fingerprint: _receiptKey,
        text:
            '合成超市\n13:52\n付款成功\n¥12.30\n付款方式 合成卡\n'
            '提现\n14:40\n提现成功\n¥7.65\n提现到 合成银行',
        seenAt: LedgerFixture.at,
      );
      await inbox.stageReceipts(matches);
      expect(await fixture.repo.list(fixture.book.id), isEmpty);
      final expense = matches.first.candidate.fingerprint;
      await fixture.repo.commitEntryDraft(
        bookId: fixture.book.id,
        scope: 'capture:$expense',
        draft: fixture.expense(1230),
        occurredAt: LedgerFixture.at,
        attemptId: expense,
        captureKey: expense,
      );
      final learned = await inbox.correction(
        fixture.book.id,
        '合成超市',
        TransactionKind.expense,
        '合成卡',
      );
      expect(learned?.categoryId, fixture.food.id);
      expect(learned?.accountId, fixture.cash.id);
      expect(
        (await inbox.correction(
          fixture.book.id,
          '合成超市',
          TransactionKind.expense,
          '另一张卡',
        ))?.accountId,
        isNull,
      );
      final withdrawal = matches.last.candidate.fingerprint;
      final saved = await fixture.repo.commitEntryDraft(
        bookId: fixture.book.id,
        scope: 'capture:$withdrawal',
        draft: Transfer(
          from: LedgerFixture.amount(fixture.cash, 765),
          to: LedgerFixture.amount(fixture.card, 765),
        ),
        occurredAt: LedgerFixture.at,
        attemptId: withdrawal,
        captureKey: withdrawal,
      );
      expect(saved.plan.kind, TransactionKind.transfer);
      expect(await inbox.pendingCount(), 0);
      await inbox.stageReceipts(matches);
      expect(await inbox.pendingCount(), 0);
      expect(await fixture.repo.checkIntegrity(), isEmpty);
    } finally {
      await db.close();
      await dir.delete(recursive: true);
    }
  });

  test('Chinese receipt amounts are exact, ranked and date-validated', () {
    final result = receipt(
      '测 试 小 票\n商品 ¥ 19.50\n实 付 金 额 ： ￥ ２９ . ８０\n2026年11月28日 11:32:04',
    );
    expect(result.minor, 2980);
    expect(result.kind, TransactionKind.expense);
    expect(result.occurredAt, DateTime(2026, 11, 28, 11, 32, 4));
    expect(receipt('总计\n￥ 89.45').minor, 8945);
    expect(receipt('实付 9.23\n实付 45.62').minor, isNull);
    expect(receipt('退款成功\n退款金额 ￥24.30').minor, isNull);
    expect(receipt('日期 2026-02-30').occurredAt, isNull);
    expect(
      receipt('日期 2026-01-02 13:34\n合计 8.20').occurredAt,
      DateTime(2026, 1, 2, 13, 34),
    );
  });

  test(
    'intake checks consent, deduplicates, and commits only on confirmed save',
    () async {
      final dir = await Directory.systemTemp.createTemp('synthetic-capture-');
      addTearDown(() => dir.delete(recursive: true));
      final db = LedgerDatabase.open(
        File.fromUri(dir.uri.resolve('ledger.sqlite')),
      );
      addTearDown(db.close);
      final seed = await LedgerFixture.create(db);
      final inbox = CaptureInbox(db);
      final time = DateTime(2026, 11, 28, 10);
      final notification = readPaymentNotice({
        'fingerprint': _noticeKey,
        'source': 'wechat',
        'kind': 'expense',
        'minor': 910,
        'at': time.millisecondsSinceEpoch,
      });
      await inbox.stage([notification], consent: false);
      expect(await inbox.list(), isEmpty);
      await inbox.stage([notification, notification], consent: true);
      expect((await inbox.list()).single.candidate, notification);
      expect(await seed.repo.list(seed.book.id), isEmpty);
      await seed.post(seed.expense(910), occurredAt: time);
      expect((await inbox.list()).single.similar, isTrue);

      Future<LedgerTransaction> commit(LedgerDraft draft) =>
          seed.repo.commitEntryDraft(
            bookId: seed.book.id,
            scope: 'capture:$_noticeKey',
            draft: draft,
            occurredAt: time,
            attemptId: 'synthetic',
            captureKey: _noticeKey,
          );
      await expectLater(
        commit(
          CashFlow.expense(LedgerFixture.amount(seed.cash, 920), [
            LedgerFixture.split(seed.food, 100),
          ]),
        ),
        throwsA(isA<LedgerException>()),
      );
      expect(await inbox.pending(_noticeKey), notification);
      expect(await seed.repo.list(seed.book.id), hasLength(1));

      final saved = await commit(seed.expense(920));
      expect(saved.source, (type: captureSourceType, key: _noticeKey));
      expect(saved.plan.postings.first.minor, -920);
      await expectLater(
        commit(seed.expense(920)),
        throwsA(isA<LedgerException>()),
      );
      await inbox.stage([notification], consent: true);
      expect(await inbox.list(), isEmpty);
      expect(await seed.repo.list(seed.book.id), hasLength(2));
      expect(await seed.repo.checkIntegrity(), isEmpty);
    },
  );

  test('dismissal has no accounting effect and pending capture data stays out of portable archives', () async {
    final dir = await Directory.systemTemp.createTemp(
      'synthetic-capture-backup-',
    );
    addTearDown(() => dir.delete(recursive: true));
    final db = LedgerDatabase.open(
      File.fromUri(dir.uri.resolve('ledger.sqlite')),
    );
    addTearDown(db.close);
    final seed = await LedgerFixture.create(db);
    final inbox = CaptureInbox(db);
    final scan = receipt('合计 12.34');
    await inbox.stage([scan], consent: false);
    await seed.repo.writeEntryDraft(seed.book.id, 'capture:$_receiptKey', '{}');
    await seed.repo.writeEntryDraft(seed.book.id, 'new', '{}');

    final archive = await LedgerBackups(dir, db).create();
    final unpacked = File.fromUri(dir.uri.resolve('decoded.sqlite'));
    await unpackBackup(archive, unpacked);
    final check = sqlite3.open(unpacked.path, mode: OpenMode.readOnly);
    try {
      expect(check.select('SELECT * FROM capture_candidates'), isEmpty);
      expect(
        check.select('SELECT scope FROM entry_drafts').single['scope'],
        'new',
      );
    } finally {
      check.close();
    }
    expect(await inbox.pending(_receiptKey), scan);
    await inbox.dismiss(_receiptKey);
    await inbox.stage([scan], consent: false);
    expect(await inbox.pending(_receiptKey), isNull);
    expect(
      await seed.repo.readEntryDraft(seed.book.id, 'capture:$_receiptKey'),
      isNull,
    );
    expect(await seed.repo.list(seed.book.id), isEmpty);
  });
}
