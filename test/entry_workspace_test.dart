import 'package:accounting/core/database/ledger_database.dart';
import 'package:accounting/features/ledger/application/entry_editor.dart';
import 'package:accounting/features/ledger/application/ledger_view_models.dart';
import 'package:accounting/features/ledger/data/drift_ledger_repository.dart';
import 'package:accounting/features/ledger/domain/ledger.dart';
import 'package:accounting/features/ledger/domain/ledger_management.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/ledger_fixture.dart';

void main() {
  late LedgerDatabase db;
  late DriftLedgerRepository repo;
  final seed = (
    name: 'Synthetic workspace',
    currency: LedgerFixture.cny,
    accounts: [(name: 'QA wallet', kind: AccountKind.asset)],
    categories: <CategoryPreset>[
      (
        label: (name: 'QA food', alternate: 'QA food'),
        kind: CategoryKind.expense,
        decoration: (symbol: LedgerSymbol.food, tint: LedgerTint.green),
        children: const [],
      ),
    ],
  );

  setUp(() {
    db = LedgerDatabase(NativeDatabase.memory());
    repo = DriftLedgerRepository(db);
  });
  tearDown(() => db.close());

  test(
    'fresh entry respects the book preference and explicit transfer origin',
    () async {
      final current = await repo.openCatalog(seed);
      final extra = await repo.createAccount(
        bookId: current.book.id,
        name: 'QA preferred wallet',
        currency: current.book.currency,
        kind: AccountKind.asset,
      );
      final catalog = await repo.catalogForBook(current.book.id);
      EntryEditor open({
        String? preference,
        String? source,
        LedgerCatalog? from,
      }) {
        final editor = EntryEditor(
          catalog: from ?? catalog,
          mode: EditorMode.create,
          anchor: null,
          available: const {},
          key: (bookId: catalog.book.id, scope: 'new'),
          actions: EntryActions(repo, () {}),
          persistence: DraftPersistence(repo),
          saved: null,
          transferFrom: source,
          defaultAccountId: preference,
        );
        addTearDown(editor.dispose);
        return editor;
      }

      final first = current.accounts.single.id;
      expect(open(preference: extra.id).input.accountId, extra.id);
      expect(open(preference: extra.id, source: first).input.accountId, first);
      expect(open(preference: 'deleted-wallet').input.accountId, first);
      final archivedCatalog = (
        book: catalog.book,
        accounts: catalog.accounts,
        categories: catalog.categories,
        categoryProfiles: catalog.categoryProfiles,
        walletProfiles: {
          ...catalog.walletProfiles,
          extra.id: (
            account: extra,
            type: WalletType.cash,
            archived: true,
            limitMinor: null,
            statementDay: null,
            paymentDay: null,
            reminder: false,
            valuationRate: null,
          ),
        },
      );
      expect(
        open(preference: extra.id, from: archivedCatalog).input.accountId,
        first,
      );
    },
  );

  test(
    'first startup creates one catalog and never fabricates transactions',
    () async {
      final catalogs = await Future.wait([
        repo.openCatalog(seed),
        repo.openCatalog(seed),
      ]);
      expect(catalogs.map((catalog) => catalog.book.id).toSet(), hasLength(1));
      final catalog = catalogs.first;
      expect(catalog.accounts.single.name, 'QA wallet');
      expect(catalog.categories.values.single.name, 'QA food');
      expect(await repo.list(catalog.book.id), isEmpty);
      expect(
        (await repo.balance(catalog.accounts.single.id)).minor,
        BigInt.zero,
      );
    },
  );

  test('draft survives closing the editor and continuous saves have distinct identities', () async {
    final catalog = await repo.openCatalog(seed);
    final key = (bookId: catalog.book.id, scope: 'new');
    final persistence = DraftPersistence(repo);
    var changes = 0;
    EntryEditor open([EntryInput? saved]) => EntryEditor(
      catalog: catalog,
      mode: EditorMode.create,
      anchor: null,
      available: const {},
      key: key,
      actions: EntryActions(repo, () => changes++),
      persistence: persistence,
      saved: saved,
    );

    final first = open()
      ..pressKey('1')
      ..pressKey('2')
      ..pressKey('+')
      ..pressKey('3');
    final attempt = first.input.attempt;
    first.dispose();

    final saved = EntryInput.decode((await persistence.read(key))!);
    expect(saved.amount, '12+3');
    expect(saved.attempt, attempt);
    final reopened = open(saved);
    addTearDown(reopened.dispose);
    expect(reopened.restored, isTrue);
    final results = await Future.wait([
      reopened.submit(continuous: true),
      reopened.submit(continuous: true),
    ]);
    expect(results, [true, false]);
    expect(reopened.input.attempt, isNot(attempt));
    expect(reopened.input.amount, '0');
    expect(await persistence.read(key), isNull);
    reopened.pressKey('6');
    expect(await reopened.submit(continuous: false), isTrue);

    final entries = await repo.list(catalog.book.id);
    expect(
      entries.map((entry) => entry.amount!.minor.abs()),
      unorderedEquals([1500, 600]),
    );
    expect(entries.map((entry) => entry.cursor.id).toSet(), hasLength(2));
    expect(changes, 2);
    expect(await repo.outbox.pending(), hasLength(2));
    expect(await persistence.read(key), isNull);
  });

  test('removing a draft rolls back with its bill and outbox, then retries idempotently', () async {
    final fixture = await LedgerFixture.create(db);
    final book = fixture.book.id;
    await repo.writeEntryDraft(book, 'new', '{}');
    await db.customStatement("""
      CREATE TRIGGER reject_draft_delete BEFORE DELETE ON entry_drafts
      BEGIN SELECT RAISE(ABORT, 'test fault'); END
      """);
    Future<LedgerTransaction> commit() => repo.commitEntryDraft(
      bookId: book,
      scope: 'new',
      draft: fixture.expense(210),
      occurredAt: LedgerFixture.at,
      attemptId: 'qa-stable-attempt',
    );
    await expectLater(commit(), throwsA(anything));
    expect(await repo.readEntryDraft(book, 'new'), '{}');
    expect(await repo.list(book), isEmpty);
    expect(await repo.outbox.pending(), isEmpty);
    expect((await repo.balance(fixture.cash.id)).minor, BigInt.zero);
    await db.customStatement('DROP TRIGGER reject_draft_delete');
    final entry = await commit();
    expect((await commit()).id, entry.id);
    expect(await repo.readEntryDraft(book, 'new'), isNull);
    expect(await repo.outbox.pending(), hasLength(1));
    expect(await repo.checkIntegrity(), isEmpty);
  });

  test(
    'a stale edit leaves the independent edit draft and newer bill intact',
    () async {
      final fixture = await LedgerFixture.create(db);
      final original = await fixture.post(fixture.expense(100));
      final newer = await repo.replace(
        id: original.id,
        expectedVersion: original.version,
        draft: fixture.expense(125),
        occurredAt: LedgerFixture.at,
      );
      final scope = 'edit:${original.id}';
      await repo.writeEntryDraft(fixture.book.id, scope, '{}');
      await expectLater(
        repo.commitEntryDraft(
          bookId: fixture.book.id,
          scope: scope,
          draft: fixture.expense(200),
          occurredAt: LedgerFixture.at,
          attemptId: 'qa-edit',
          existingId: original.id,
          expectedVersion: original.version,
        ),
        throwsA(
          isA<LedgerException>().having(
            (e) => e.code,
            'code',
            LedgerError.staleVersion,
          ),
        ),
      );
      expect((await repo.find(original.id))!.version, newer.version);
      expect(await repo.readEntryDraft(fixture.book.id, scope), '{}');
    },
  );
}
