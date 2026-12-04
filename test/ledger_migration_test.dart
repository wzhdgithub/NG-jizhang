import 'dart:io';

import 'package:accounting/core/database/ledger_database.dart';
import 'package:accounting/features/ledger/data/drift_ledger_repository.dart';
import 'package:accounting/features/ledger/domain/ledger.dart';
import 'package:accounting/features/ledger/domain/ledger_management.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/ledger_fixture.dart';
import 'support/legacy_ledger_fixture.dart';

void main() {
  test(
    'v1 migrations retain the ledger, outbox and device across a fresh open',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'accounting-migration-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final file = File.fromUri(directory.uri.resolve('test.sqlite'));
      final legacy = LegacyLedgerDatabase(file);
      try {
        await writeLegacyLedger(legacy);
      } finally {
        await legacy.close();
      }

      final db = LedgerDatabase.open(file);
      addTearDown(db.close);
      final repo = DriftLedgerRepository(db);
      final stored = (await repo.find('v1-bill'))!;
      expect(stored.version, 'v1-revision');
      expect(stored.source, isNull);
      expect(stored.plan.allocations.single.minor, 125);
      expect((await repo.balance('v1-cash')).minor, -BigInt.from(125));
      expect(await repo.outbox.localDeviceId(), 'v1-device');
      expect((await repo.outbox.pending()).single.id, 'v1-operation');
      final fixture = await LedgerFixture.create(db);
      const source = (type: 'synthetic-upgrade', key: 'new-row');
      final first = await fixture.post(fixture.expense(10), source: source);
      expect(
        (await fixture.post(fixture.expense(10), source: source)).id,
        first.id,
      );
      expect(await repo.checkIntegrity(), isEmpty);
      expect(
        (await db.one('PRAGMA user_version'))!.read<int>('user_version'),
        10,
      );
      expect(
        (await db.one('PRAGMA foreign_keys'))!.read<int>('foreign_keys'),
        1,
      );
    },
  );

  test(
    'a later DDL failure rolls back the earlier table and schema version',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'accounting-migration-failure-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final file = File.fromUri(directory.uri.resolve('test.sqlite'));
      final legacy = LegacyLedgerDatabase(file);
      try {
        await writeLegacyLedger(legacy);
        await legacy.customStatement(
          'CREATE INDEX deleted_transactions_by_date ON books(name)',
        );
      } finally {
        await legacy.close();
      }

      final failed = LedgerDatabase(NativeDatabase(file));
      try {
        await expectLater(
          failed.rows('PRAGMA user_version'),
          throwsA(anything),
        );
      } finally {
        await failed.close();
      }

      final inspect = LegacyLedgerDatabase(file);
      try {
        expect(
          (await inspect.one('PRAGMA user_version'))!.read<int>('user_version'),
          1,
        );
        expect(
          await inspect.one(
            "SELECT name FROM sqlite_schema WHERE name = 'transaction_sources'",
          ),
          isNull,
        );
        expect(
          (await inspect.one(
            "SELECT version_id FROM transactions WHERE id = 'v1-bill'",
          ))!.read<String>('version_id'),
          'v1-revision',
        );
        await inspect.customStatement(
          'DROP INDEX deleted_transactions_by_date',
        );
      } finally {
        await inspect.close();
      }
      final retried = LedgerDatabase.open(file);
      addTearDown(retried.close);
      expect(
        (await retried.one('PRAGMA user_version'))!.read<int>('user_version'),
        10,
      );
      expect(
        (await DriftLedgerRepository(retried).find('v1-bill'))!.plan.kind,
        TransactionKind.expense,
      );
    },
  );
  test(
    'v2 goes directly to v6 without changing an existing accounting aggregate',
    () async {
      final directory = await Directory.systemTemp.createTemp('accounting-v2-');
      addTearDown(() => directory.delete(recursive: true));
      final file = File.fromUri(directory.uri.resolve('test.sqlite'));
      final v2 = _V2Database(file);
      late LedgerTransaction saved;
      late String bookId;
      try {
        final fixture = await LedgerFixture.create(v2);
        bookId = fixture.book.id;
        saved = await fixture.post(
          fixture.expense(125),
          source: (type: 'qa', key: 'existing'),
        );
        expect(
          await v2.one(
            "SELECT name FROM sqlite_schema WHERE name = 'entry_drafts'",
          ),
          isNull,
        );
      } finally {
        await v2.close();
      }

      final v3 = LedgerDatabase.open(file);
      addTearDown(v3.close);
      final repo = DriftLedgerRepository(v3);
      expect(
        (await v3.one('PRAGMA user_version'))!.read<int>('user_version'),
        10,
      );
      expect((await repo.find(saved.id))!.version, saved.version);
      expect((await repo.find(saved.id))!.source, saved.source);
      expect((await repo.outbox.pending()).single.transactionId, saved.id);
      await repo.writeEntryDraft(bookId, 'new', '{}');
      expect(await repo.readEntryDraft(bookId, 'new'), '{}');
      expect(await repo.checkIntegrity(), isEmpty);
    },
  );

  test(
    'v3 preserves its draft while initializing management tables in v6',
    () async {
      final directory = await Directory.systemTemp.createTemp('accounting-v3-');
      addTearDown(() => directory.delete(recursive: true));
      final file = File.fromUri(directory.uri.resolve('test.sqlite'));
      final database = _V3Database(file);
      late LedgerFixture before;
      try {
        before = await LedgerFixture.create(database);
        await before.repo.writeEntryDraft(
          before.book.id,
          'new',
          '{"schema":1}',
        );
        await before.post(before.expense(125));
      } finally {
        await database.close();
      }
      final next = LedgerDatabase.open(file);
      addTearDown(next.close);
      final repo = DriftLedgerRepository(next);
      expect(
        (await next.one('PRAGMA user_version'))!.read<int>('user_version'),
        10,
      );
      expect(await repo.readEntryDraft(before.book.id, 'new'), '{"schema":1}');
      expect((await repo.list(before.book.id)).single.amount!.minor, -125);
      expect((await repo.wallets(before.book.id)).length, 2);
      expect(await repo.tags(before.book.id), isEmpty);
      expect(await repo.checkIntegrity(), isEmpty);
    },
  );

  test('v4 upgrades to v6 with existing tag relationships intact', () async {
    final directory = await Directory.systemTemp.createTemp('accounting-v4-');
    addTearDown(() => directory.delete(recursive: true));
    final file = File.fromUri(directory.uri.resolve('test.sqlite'));
    final v4 = _V4Database(file);
    late String bookId;
    late String entryId;
    try {
      final fixture = await LedgerFixture.create(v4);
      bookId = fixture.book.id;
      final entry = await fixture.post(
        fixture.expense(650),
        occurredAt: DateTime(2026, 11, 2),
      );
      entryId = entry.id;
      final tag = await fixture.repo.saveTag(bookId, 'Prior schema tag');
      await fixture.repo.setEntryTags(
        (id: entry.id, version: entry.version),
        {tag.id},
      );
    } finally {
      await v4.close();
    }
    final v6 = LedgerDatabase.open(file);
    addTearDown(v6.close);
    final repo = DriftLedgerRepository(v6);
    expect(
      (await v6.one('PRAGMA user_version'))!.read<int>('user_version'),
      10,
    );
    expect(
      await v6.one(
        'SELECT merchant, uncertain FROM capture_candidates LIMIT 1',
      ),
      isNull,
    );
    expect((await repo.tagsForEntry(entryId)).single.name, 'Prior schema tag');
    final month = calendarMonth(DateTime(2026, 11));
    await repo.saveBudget(
      bookId: bookId,
      categoryId: null,
      range: month,
      minor: 1000,
      monthly: true,
      rollover: false,
    );
    expect(
      (await repo.budgets(bookId, month.start)).single.remaining,
      BigInt.from(350),
    );
  });

  test(
    'v5 preserves an existing budget and adds the extension tables',
    () async {
      final directory = await Directory.systemTemp.createTemp('accounting-v5-');
      addTearDown(() => directory.delete(recursive: true));
      final file = File.fromUri(directory.uri.resolve('test.sqlite'));
      final v5 = _V5Database(file);
      final fixture = await LedgerFixture.create(v5);
      final month = calendarMonth(DateTime(2026, 11));
      await fixture.repo.saveBudget(
        bookId: fixture.book.id,
        categoryId: null,
        range: month,
        minor: 5100,
        monthly: true,
        rollover: false,
      );
      final bill = await fixture.post(fixture.expense(900));
      await v5.close();

      final current = LedgerDatabase.open(file);
      addTearDown(current.close);
      final repo = DriftLedgerRepository(current);
      expect(
        (await repo.budgets(fixture.book.id, month.start)).single.remaining,
        BigInt.from(4200),
      );
      await repo.markReimbursement((await repo.find(bill.id))!);
      expect(
        (await repo.reimbursements(fixture.book.id)).single.remainingMinor,
        900,
      );
      expect(await repo.attachments(bill.id), isEmpty);
      expect(await repo.checkIntegrity(), isEmpty);
    },
  );

  test('concurrent first opens initialize one schema and one device', () async {
    final directory = await Directory.systemTemp.createTemp(
      'accounting-first-open-',
    );
    addTearDown(() => directory.delete(recursive: true));
    final file = File.fromUri(directory.uri.resolve('test.sqlite'));
    final first = LedgerDatabase.open(file);
    final second = LedgerDatabase.open(file);
    addTearDown(first.close);
    addTearDown(second.close);
    final devices = await Future.wait([
      DriftLedgerRepository(first).outbox.localDeviceId(),
      DriftLedgerRepository(second).outbox.localDeviceId(),
    ]);
    expect(devices.toSet(), hasLength(1));
    expect(
      (await first.one('PRAGMA user_version'))!.read<int>('user_version'),
      10,
    );
  });
}

final class _V5Database extends LedgerDatabase {
  _V5Database(File file) : super(NativeDatabase(file));

  @override
  int get schemaVersion => 5;
}

final class _V4Database extends LedgerDatabase {
  _V4Database(File file) : super(NativeDatabase(file));

  @override
  int get schemaVersion => 4;
}

final class _V3Database extends LedgerDatabase {
  _V3Database(File file) : super(NativeDatabase(file));

  @override
  int get schemaVersion => 3;
}

final class _V2Database extends LedgerDatabase {
  _V2Database(File file) : super(NativeDatabase(file));

  @override
  int get schemaVersion => 2;
}
