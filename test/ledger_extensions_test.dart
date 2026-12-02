import 'dart:convert';
import 'dart:io';

import 'package:accounting/app/bootstrap/app.dart';
import 'package:accounting/app/bootstrap/ledger_storage.dart';
import 'package:accounting/app/router/app_router.dart';
import 'package:accounting/app/theme/visual_settings.dart';
import 'package:accounting/core/database/ledger_database.dart';
import 'package:accounting/features/ledger/application/entry_editor.dart';
import 'package:accounting/features/ledger/application/ledger_view_models.dart';
import 'package:accounting/features/ledger/data/drift_ledger_repository.dart';
import 'package:accounting/features/ledger/domain/ledger.dart';
import 'package:accounting/features/ledger/domain/ledger_extensions.dart';
import 'package:drift/native.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/ledger_fixture.dart';

void main() {
  late LedgerDatabase db;
  late LedgerFixture fixture;
  late DriftLedgerRepository repo;

  setUp(() async {
    db = LedgerDatabase(NativeDatabase.memory());
    fixture = await LedgerFixture.create(db);
    repo = fixture.repo;
  });
  tearDown(() => db.close());

  test(
    'a split survives draft restore and is copied to a quick template',
    () async {
      final catalog = await repo.catalogForBook(fixture.book.id);
      final key = (bookId: fixture.book.id, scope: 'new');
      final persistence = DraftPersistence(repo);
      EntryEditor open([EntryInput? input]) => EntryEditor(
        catalog: catalog,
        mode: EditorMode.create,
        anchor: null,
        available: const {},
        key: key,
        actions: EntryActions(repo, () {}),
        persistence: persistence,
        saved: input,
      );
      final splits = [
        LedgerFixture.split(fixture.food, 320),
        LedgerFixture.split(fixture.travel, 180),
      ];
      final editor = open();
      editor.update(editor.input.copyWith(amount: '5.00', splits: splits));
      editor.dispose();

      final recovered = open(EntryInput.decode((await persistence.read(key))!));
      addTearDown(recovered.dispose);
      expect(recovered.splits, splits);
      recovered.update(recovered.input.copyWith(amount: '5.01'));
      expect(await recovered.submit(continuous: false), isFalse);
      expect(await repo.list(fixture.book.id), isEmpty);

      recovered.update(recovered.input.copyWith(amount: '5.00'));
      expect(await recovered.submit(continuous: false), isTrue);
      final summary = (await repo.list(fixture.book.id)).single;
      final bill = (await repo.find(summary.cursor.id))!;
      await repo.saveTemplate(
        fixture.book.id,
        'Lunch and transit',
        EntryBlueprint.fromBill(bill),
      );
      final template = (await repo.templates(fixture.book.id)).single;
      final fresh = open();
      addTearDown(fresh.dispose);
      fresh.applyTemplate(template.entry);
      expect(await fresh.submit(continuous: false), isTrue);
      final all = await repo.list(fixture.book.id);
      expect(all, hasLength(2));
      expect(await repo.checkIntegrity(), isEmpty);
      expect((await repo.totals(fixture.book.id)).expense, BigInt.from(1000));
    },
  );

  test(
    'two database connections catch up once and keep end-of-month cadence',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'accounting-recurring-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final file = File.fromUri(directory.uri.resolve('ledger.sqlite'));
      final firstConnection = LedgerDatabase.open(file);
      final secondConnection = LedgerDatabase.open(file);
      addTearDown(firstConnection.close);
      addTearDown(secondConnection.close);
      final fixture = await LedgerFixture.create(firstConnection);
      final repo = fixture.repo;
      final background = DriftLedgerRepository(secondConnection);
      final book = fixture.book.id;
      final first = DateTime(2024, 1, 31, 8, 15);
      final end = DateTime(2024, 4, 1);
      final blueprint = EntryBlueprint(
        kind: TransactionKind.expense,
        account: LedgerFixture.amount(fixture.cash, 280),
        allocations: [LedgerFixture.split(fixture.food, 280)],
      );
      await repo.saveRecurringRule(
        bookId: book,
        name: 'Monthly',
        entry: blueprint,
        interval: RecurringInterval.monthly,
        next: first,
        enabled: true,
        remind: true,
      );
      final runs = await Future.wait([
        repo.generateDue(end),
        background.generateDue(end),
      ]);
      expect(runs.fold(0, (sum, value) => sum + value.entered), 3);
      expect(runs.fold(0, (sum, value) => sum + value.reminders), 3);
      expect(
        (await repo.recurringRules(book)).single.next,
        DateTime(2024, 4, 30, 8, 15),
      );
      final rows = await repo.list(book);
      expect(rows.map((row) => row.cursor.occurredAt.toLocal().day), [
        31,
        29,
        31,
      ]);
      expect(rows.map((row) => row.cursor.id).toSet(), hasLength(3));
      final rule = (await repo.recurringRules(book)).single;
      await repo.saveRecurringRule(
        bookId: book,
        name: 'Paused',
        entry: blueprint,
        interval: rule.interval,
        next: rule.next,
        enabled: false,
        remind: false,
        previous: rule,
      );
      expect((await repo.generateDue(DateTime(2024, 5))).entered, 0);
      expect(await repo.outbox.pending(), hasLength(3));
    },
  );

  test(
    'failed periodic cursor write rolls back its bill and can be retried',
    () async {
      final book = fixture.book.id;
      final date = DateTime(2025, 1, 1);
      await repo.saveRecurringRule(
        bookId: book,
        name: 'Repeat',
        interval: RecurringInterval.daily,
        next: date,
        enabled: true,
        remind: false,
        entry: EntryBlueprint(
          kind: TransactionKind.expense,
          account: LedgerFixture.amount(fixture.cash, 110),
          allocations: [LedgerFixture.split(fixture.food, 110)],
        ),
      );
      await db.customStatement("""
      CREATE TRIGGER reject_occurrence BEFORE UPDATE OF occurrence ON recurring_rules
      BEGIN SELECT RAISE(ABORT, 'test failure'); END
      """);
      await expectLater(repo.generateDue(date), throwsA(anything));
      expect(await repo.list(book), isEmpty);
      expect(await repo.outbox.pending(), isEmpty);
      await db.customStatement('DROP TRIGGER reject_occurrence');
      expect((await repo.generateDue(date)).entered, 1);
      expect((await repo.generateDue(date)).entered, 0);
    },
  );

  test(
    'a blocked rule can recover with compatible account and splits',
    () async {
      final book = fixture.book.id;
      final next = DateTime(2026, 12, 1, 8);
      final blueprint = EntryBlueprint(
        kind: TransactionKind.expense,
        account: LedgerFixture.amount(fixture.cash, 300),
        allocations: [LedgerFixture.split(fixture.food, 300)],
      );
      await repo.saveRecurringRule(
        bookId: book,
        name: 'Trip',
        interval: RecurringInterval.weekly,
        next: next,
        enabled: true,
        remind: false,
        entry: blueprint,
      );
      await repo.removeCategory(book, fixture.food.id);
      expect((await repo.generateDue(next)).entered, 0);
      final blocked = (await repo.recurringRules(book)).single;
      expect(blocked.blocked, isTrue);
      await repo.saveRecurringRule(
        bookId: book,
        name: blocked.name,
        interval: blocked.interval,
        next: blocked.next,
        enabled: true,
        remind: false,
        previous: blocked,
        entry: EntryBlueprint(
          kind: blueprint.kind,
          account: AccountAmount(fixture.card.id, blueprint.account.amount),
          allocations: [LedgerFixture.split(fixture.travel, 300)],
        ),
      );
      expect((await repo.generateDue(next)).entered, 1);
      expect((await repo.generateDue(next)).entered, 0);
      final bill = (await repo.list(book)).single;
      expect(bill.accountId, fixture.card.id);
      expect(bill.categoryId, fixture.travel.id);
      expect(
        (await repo.recurringRules(book)).single.next,
        DateTime(2026, 12, 8, 8),
      );
      expect(await repo.checkIntegrity(), isEmpty);
    },
  );

  testWidgets('edit recurring can repair an archived category in place', (
    tester,
  ) async {
    final book = fixture.book.id;
    final next = DateTime.now().subtract(const Duration(days: 1));
    await tester.runAsync(() async {
      await repo.activateBook(book);
      await repo.saveRecurringRule(
        bookId: book,
        name: 'QA recurring repair',
        interval: RecurringInterval.weekly,
        next: next,
        enabled: true,
        remind: false,
        entry: EntryBlueprint(
          kind: TransactionKind.expense,
          account: LedgerFixture.amount(fixture.cash, 300),
          allocations: [LedgerFixture.split(fixture.food, 300)],
        ),
      );
      await repo.removeCategory(book, fixture.food.id);
      await repo.generateDue(next);
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          initialLocationProvider.overrideWithValue('/recurring'),
          ledgerDatabaseProvider.overrideWithValue(db),
          deviceAppearanceProvider.overrideWith(
            (ref) async => (accent: null, lowMemory: true),
          ),
        ],
        child: const AccountingApp(locale: Locale('en')),
      ),
    );
    await tester.pumpAndSettle();
    final rule = find.text('QA recurring repair');
    await tester.tap(rule);
    await tester.pumpAndSettle();
    await tester.tap(find.text(fixture.food.name));
    await tester.pumpAndSettle();
    await tester.tap(find.text(fixture.travel.name));
    await tester.pumpAndSettle();
    final apply = find.text('Apply');
    await tester.ensureVisible(apply);
    await tester.tap(apply);
    await tester.pumpAndSettle();
    expect(find.text('Edit recurring rule'), findsNothing);
    await tester.runAsync(() async {
      final repaired = (await repo.recurringRules(book)).single;
      expect(repaired.blocked, isFalse);
      expect(repaired.entry.allocations.single.categoryId, fixture.travel.id);
      expect((await repo.list(book)).single.categoryId, fixture.travel.id);
    });
  });

  test('partial reimbursement offsets expense, credits chosen account and supports recovery', () async {
    final book = fixture.book.id;
    final target = await repo.createAccount(
      bookId: book,
      name: 'QA bank',
      currency: fixture.cash.currency,
      kind: AccountKind.asset,
    );
    final bill = await fixture.post(
      CashFlow.expense(LedgerFixture.amount(fixture.cash, 1000), [
        LedgerFixture.split(fixture.food, 600),
        LedgerFixture.split(fixture.travel, 400),
      ]),
    );
    await repo.markReimbursement(bill);
    final paidAt = bill.occurredAt.add(const Duration(hours: 4));
    Future<LedgerTransaction> record(String attempt, int minor) =>
        repo.recordReimbursement(
          id: bill.id,
          attempt: attempt,
          receivingAccount: target.id,
          minor: minor,
          occurredAt: paidAt,
        );
    final first = await record('qa-part', 700);
    expect((await record('qa-part', 700)).id, first.id);
    expect((await repo.reimbursement(bill.id))!.remainingMinor, 300);
    await expectLater(record('qa-over', 301), throwsA(isA<LedgerException>()));
    await record('qa-final', 300);
    expect((await repo.reimbursement(bill.id))!.remainingMinor, 0);
    expect((await repo.balance(fixture.cash.id)).minor, BigInt.from(-1000));
    expect((await repo.balance(target.id)).minor, BigInt.from(1000));
    expect((await repo.totals(book)).expense, BigInt.zero);
    expect((await repo.totals(book)).income, BigInt.zero);
    final removed = await repo.delete(first.id, expectedVersion: first.version);
    expect((await repo.reimbursement(bill.id))!.remainingMinor, 700);
    final restored = await repo.restore(
      first.id,
      expectedVersion: removed.version,
    );
    expect(restored.plan.postings.first.accountId, target.id);
    expect((await repo.reimbursements(book)).single.paidMinor, 1000);
    expect(await repo.checkIntegrity(), isEmpty);
  });

  test('attachments persist through recycle and can be removed from their own bill', () async {
    final bill = await fixture.post(fixture.expense(300));
    final second = await fixture.post(fixture.expense(500));
    final bytes = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+j2xcAAAAASUVORK5CYII=',
    );
    await repo.addAttachment(bill.id, (image: bytes, thumbnail: bytes));
    final image = (await repo.attachments(bill.id)).single;
    expect(image.thumbnail, bytes);
    expect(await repo.attachmentImage(second.id, image.id), isNull);
    final removed = await repo.delete(bill.id, expectedVersion: bill.version);
    expect(await repo.attachmentImage(bill.id, image.id), bytes);
    await expectLater(
      repo.removeAttachment(bill.id, image.id),
      throwsA(isA<LedgerException>()),
    );
    await repo.restore(bill.id, expectedVersion: removed.version);
    await repo.removeAttachment(bill.id, image.id);
    expect(await repo.attachments(bill.id), isEmpty);
    expect(await repo.checkIntegrity(), isEmpty);
  });
}
