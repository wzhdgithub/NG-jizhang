import 'package:accounting/app/router/ledger_shared_surface.dart';

import 'dart:ui' as ui;

import 'package:accounting/app/bootstrap/app.dart';
import 'package:accounting/app/bootstrap/ledger_storage.dart';
import 'package:accounting/app/router/app_router.dart';
import 'package:accounting/app/theme/app_theme.dart';
import 'package:accounting/app/theme/prism_strings.dart';
import 'package:accounting/app/theme/visual_settings.dart';
import 'package:accounting/core/database/ledger_database.dart';
import 'package:accounting/design_system/components.dart';
import 'package:accounting/features/ledger/application/entry_editor.dart';
import 'package:accounting/features/ledger/application/ledger_view_models.dart';
import 'package:accounting/features/ledger/data/drift_ledger_repository.dart';
import 'package:accounting/features/ledger/domain/ledger.dart';
import 'package:accounting/features/ledger/presentation/entry_categories.dart';
import 'package:accounting/features/ledger/presentation/entry_sheet.dart';
import 'package:accounting/features/ledger/presentation/entry_split_form.dart';
import 'package:accounting/l10n/generated/app_localizations.dart';
import 'package:drift/native.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/ledger_fixture.dart';

void main() {
  testWidgets('bill menu consumes a hold and reuses confirmed entry actions', (
    tester,
  ) async {
    final database = LedgerDatabase(NativeDatabase.memory());
    addTearDown(database.close);
    final seed = (await tester.runAsync(() async {
      final fixture = await LedgerFixture.create(database);
      final entry = await fixture.post(fixture.expense(1250));
      final catalog = await fixture.repo.catalogForBook(fixture.book.id);
      return (fixture: fixture, entry: entry, catalog: catalog);
    }))!;
    await tester.binding.setSurfaceSize(const Size(390, 860));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ledgerDatabaseProvider.overrideWithValue(database),
          ledgerRepositoryProvider.overrideWithValue(seed.fixture.repo),
          ledgerCatalogProvider.overrideWith((_, _) async => seed.catalog),
          systemMotionScaleProvider.overrideWith((_) => Stream.value(1.0)),
        ],
        child: const AccountingApp(locale: Locale('en')),
      ),
    );
    await tester.pumpAndSettle();
    final repo = seed.fixture.repo;
    final bill = seed.entry.id;
    final book = seed.fixture.book.id;
    final copy = find.text('Copy transaction');
    Finder homeBill(String id) => find.byKey(ValueKey('activity-row-$id'));
    final browseBill = find.byKey(ValueKey('browse-$bill'));
    Future<void> hold(Finder row) async {
      await tester.ensureVisible(row);
      await tester.pumpAndSettle();
      await tester.longPress(row.hitTestable());
      await tester.pumpAndSettle();
      expect(copy, findsOneWidget);
      expect(find.text('Entry details'), findsNothing);
    }

    await hold(homeBill(bill));
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(copy, findsNothing);
    await hold(homeBill(bill));
    await tester.tapAt(const Offset(5, 90));
    await tester.pumpAndSettle();
    expect(copy, findsNothing);
    await tester.tap(find.bySemanticsLabel('Search activity'));
    await tester.pumpAndSettle();
    await hold(browseBill);
    await tester.tap(find.text('Change category'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('QA travel'));
    await tester.pumpAndSettle();
    expect(
      (await repo.find(bill))!.plan.allocations.single.categoryId,
      seed.fixture.travel.id,
    );

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Filters'));
    await tester.pumpAndSettle();
    await hold(browseBill);
    await tester.tap(find.text('Edit entry'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<EntrySheet>(find.byType(EntrySheet)).mode,
      EditorMode.edit,
    );
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    await hold(homeBill(bill));
    await tester.tap(copy);
    await tester.pumpAndSettle();
    final sheet = find.byType(EntrySheet);
    expect(tester.widget<EntrySheet>(sheet).mode, EditorMode.copy);
    expect(find.text('¥12.50'), findsOneWidget);
    expect(await repo.list(book), hasLength(1));
    await tester.tap(find.text('Save entry'));
    await tester.pumpAndSettle();
    final entries = await repo.list(book);
    expect(entries, hasLength(2));
    final copied = entries.singleWhere((item) => item.cursor.id != bill);
    expect(
      copied.amount,
      entries.singleWhere((item) => item.cursor.id == bill).amount,
    );
    expect(copied.categoryId, seed.fixture.travel.id);

    final delete = find.text('Delete entry');
    await hold(homeBill(copied.cursor.id));
    await tester.tap(delete);
    await tester.pumpAndSettle();
    expect(find.text('Delete this entry?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(await repo.list(book), hasLength(2));
    await hold(homeBill(copied.cursor.id));
    await tester.tap(delete);
    await tester.pumpAndSettle();
    expect(find.text('Delete this entry?'), findsOneWidget);
    await tester.tap(delete);
    await tester.pumpAndSettle();
    expect((await repo.list(book)).single.cursor.id, bill);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('quick entry keeps header, root grid and keypad anchored', (
    tester,
  ) async {
    final database = LedgerDatabase(NativeDatabase.memory());
    addTearDown(database.close);
    final editor = (await tester.runAsync(() async {
      final fixture = await LedgerFixture.create(database);
      Future<Category> add(String name, {String? parent}) async {
        final category = await fixture.repo.createCategory(
          bookId: fixture.book.id,
          name: name,
          kind: CategoryKind.expense,
        );
        if (parent != null) {
          await database.customStatement(
            'UPDATE categories SET parent_id = ? WHERE id = ?',
            [parent, category.id],
          );
        }
        return category;
      }

      final child = await add('QA child', parent: fixture.food.id);
      await add('QA grandchild with a very long custom name', parent: child.id);
      await add('QA transit child', parent: fixture.travel.id);
      for (var i = 0; i < 28; i++) {
        await add('QA category $i');
      }
      return EntryEditor(
        catalog: await fixture.repo.catalogForBook(fixture.book.id),
        mode: EditorMode.create,
        anchor: null,
        available: const {},
        key: (bookId: fixture.book.id, scope: 'new'),
        actions: EntryActions(fixture.repo, () {}),
        persistence: DraftPersistence(fixture.repo),
        saved: null,
      );
    }))!;
    addTearDown(editor.dispose);
    await tester.binding.setSurfaceSize(const Size(392, 850));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ledgerDatabaseProvider.overrideWithValue(database),
          initialLocationProvider.overrideWithValue('/entry'),
          editorProvider.overrideWith((ref, request) async => editor),
          systemMotionScaleProvider.overrideWith((_) => Stream.value(1.0)),
        ],
        child: const AccountingApp(locale: Locale('en')),
      ),
    );
    await tester.pumpAndSettle();
    Finder inSheet(String label) => find.descendant(
      of: find.byType(EntrySheet),
      matching: find.text(label),
    );
    final expense = inSheet('Expense');
    final income = inSheet('Income');
    final transfer = inSheet('Transfer');
    final food = inSheet('QA food');
    final travel = inSheet('QA travel');
    final key = inSheet('5');
    final expenseStart = tester.getCenter(expense);
    final travelStart = tester.getCenter(travel);
    final keyStart = tester.getCenter(key);
    await tester.tap(food);
    await tester.pumpAndSettle();
    await tester.tap(inSheet('QA child'));
    await tester.pumpAndSettle();
    final grandchild = inSheet('QA grandchild with a very long custom name');
    await tester.tap(grandchild);
    await tester.pumpAndSettle();
    expect(
      editor.catalog.categories[editor.input.categoryId]!.name,
      contains('QA grandchild'),
    );
    expect(tester.getCenter(expense), expenseStart);
    expect(tester.getCenter(travel), travelStart);
    expect(tester.getCenter(key), keyStart);
    await tester.tap(travel);
    await tester.pump();
    await tester.tap(income);
    await tester.pump();
    await tester.tap(transfer);
    await tester.pumpAndSettle();
    expect(find.byType(EntryCategories), findsNothing);
    expect(find.byType(EntryCategories), findsNothing);
    expect(tester.getCenter(key), keyStart);
    expect(editor.input.kind, TransactionKind.transfer);
    await tester.tap(expense);
    await tester.pumpAndSettle();
    expect(tester.getCenter(travel), travelStart);
    expect(tester.getCenter(key), keyStart);
    await tester.tap(key);
    await tester.pump();
    expect(editor.input.amount, '5');
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(() => editor.persistence.flush(editor.key));
  });

  testWidgets('attachment expands, zooms, and cancels or removes', (
    tester,
  ) async {
    final database = LedgerDatabase(NativeDatabase.memory());
    addTearDown(database.close);
    final seed = (await tester.runAsync(() async {
      final fixture = await LedgerFixture.create(database);
      final bill = await fixture.post(fixture.expense(1200));
      final recorder = ui.PictureRecorder();
      ui.Canvas(recorder).drawColor(const Color(0xFF527D98), ui.BlendMode.src);
      final picture = recorder.endRecording();
      final image = await picture.toImage(384, 256);
      picture.dispose();
      final png = (await image.toByteData(format: ui.ImageByteFormat.png))!
          .buffer
          .asUint8List();
      image.dispose();
      await fixture.repo.addAttachment(bill.id, (image: png, thumbnail: png));
      final attachment = (await fixture.repo.attachments(bill.id)).single;
      return (bill: bill.id, attachment: attachment.id, repo: fixture.repo);
    }))!;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ledgerDatabaseProvider.overrideWithValue(database),
          initialLocationProvider.overrideWithValue('/details/${seed.bill}'),
          systemMotionScaleProvider.overrideWith((_) => Stream.value(1.0)),
        ],
        child: const AccountingApp(locale: Locale('en')),
      ),
    );
    await tester.pumpAndSettle();

    final thumbnail = find.byKey(ValueKey(seed.attachment));
    final fullImage = find.descendant(
      of: find.byType(InteractiveViewer),
      matching: find.byType(Image),
    );
    final shared = find.byWidgetPredicate(
      (widget) =>
          widget is LedgerSharedSurface &&
          widget.origin != null &&
          widget.progress < 1,
    );
    await tester.ensureVisible(thumbnail);
    await tester.pumpAndSettle();
    final preview = find.descendant(
      of: thumbnail,
      matching: find.byType(Image),
    );
    await tester.runAsync(
      () => precacheImage(
        tester.widget<Image>(preview).image,
        tester.element(preview),
      ),
    );
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await tester.tap(thumbnail);
      await Future<void>.delayed(const Duration(milliseconds: 150));
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 45));
    expect(fullImage, findsOneWidget);
    expect(shared, findsOneWidget);
    expect(find.byType(Hero), findsNothing);
    expect(tester.getRect(fullImage).width, greaterThan(76));
    final openingSize = tester.getSize(fullImage);
    await tester.pumpAndSettle();
    expect(shared, findsNothing);
    expect(fullImage, findsOneWidget);
    expect(tester.getSize(fullImage), openingSize);

    await tester.runAsync(
      () => precacheImage(
        tester.widget<Image>(fullImage).image,
        tester.element(fullImage),
      ),
    );
    await tester.pumpAndSettle();
    final center = tester.getCenter(fullImage);
    final initialWidth = tester.getRect(fullImage).width;
    expect(initialWidth, greaterThan(0));
    final left = await tester.startGesture(center - const Offset(30, 0));
    final right = await tester.startGesture(center + const Offset(30, 0));
    await left.moveTo(center - const Offset(80, 0));
    await right.moveTo(center + const Offset(80, 0));
    await left.moveTo(center - const Offset(115, 0));
    await right.moveTo(center + const Offset(115, 0));
    await tester.pump();
    expect(tester.getRect(fullImage).width, greaterThan(initialWidth));
    await left.up();
    await right.up();
    await tester.pumpAndSettle();

    await tester.tap(find.text('Remove image'));
    await tester.pumpAndSettle();
    expect(find.text('Apply'), findsOneWidget);
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(shared, findsNothing);
    expect(fullImage, findsOneWidget);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    expect(thumbnail, findsOneWidget);
    expect(await seed.repo.attachments(seed.bill), hasLength(1));

    await tester.runAsync(() async {
      await tester.tap(thumbnail);
      await Future<void>.delayed(const Duration(milliseconds: 150));
    });
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove image'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();
    expect(fullImage, findsNothing);
    expect(thumbnail, findsNothing);
    expect(await seed.repo.attachments(seed.bill), isEmpty);
    expect(tester.takeException(), isNull);
  });

  for (final reduced in [false, true]) {
    testWidgets(
      'split rows stay attached to their inputs during edits ($reduced)',
      (tester) async {
        final database = LedgerDatabase(NativeDatabase.memory());
        addTearDown(database.close);
        final editor = (await tester.runAsync(() async {
          final fixture = await LedgerFixture.create(database);
          await fixture.repo.createCategory(
            bookId: fixture.book.id,
            name: 'QA stationery',
            kind: CategoryKind.expense,
          );
          return EntryEditor(
            catalog: await fixture.repo.catalogForBook(fixture.book.id),
            mode: EditorMode.create,
            anchor: null,
            available: const {},
            key: (bookId: fixture.book.id, scope: 'new'),
            actions: EntryActions(fixture.repo, () {}),
            persistence: DraftPersistence(fixture.repo),
            saved: EntryInput(
              attempt: 'synthetic-motion-test',
              kind: TransactionKind.expense,
              date: LedgerFixture.at,
              accountId: fixture.cash.id,
              categoryId: fixture.food.id,
              amount: '12.00',
            ),
          );
        }))!;
        addTearDown(editor.dispose);
        await tester.binding.setSurfaceSize(const Size(800, 1000));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        tester.platformDispatcher.accessibilityFeaturesTestValue =
            FakeAccessibilityFeatures(disableAnimations: reduced);
        addTearDown(
          tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
        );
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              systemMotionScaleProvider.overrideWith((_) => Stream.value(1.0)),
            ],
            child: WidgetsApp(
              color: AppTheme.seed,
              locale: const Locale('en'),
              localizationsDelegates: const [
                AppLocalizations.delegate,
                PrismStrings.delegate,
              ],
              supportedLocales: AppLocalizations.supportedLocales,
              builder: (_, child) => AppTheme(child: child!),
              onGenerateRoute: (settings) => PageRouteBuilder<void>(
                settings: settings,
                pageBuilder: (context, _, _) => Center(
                  child: LedgerButton(
                    label: 'Synthetic split form',
                    onPressed: () => editEntrySplits(context, editor),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Synthetic split form'));
        await tester.pumpAndSettle();

        final fields = find.byType(EditableText);
        expect(fields, findsNWidgets(2));
        await tester.enterText(fields.last, '7');
        final retained = tester.widget<EditableText>(fields.last).controller;
        await tester.pumpAndSettle();

        await tester.tap(find.text('Add split'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 40));
        await tester.tap(find.text('Remove split').first);
        await tester.pumpAndSettle();
        expect(fields, findsNWidgets(2));
        expect(
          tester.widget<EditableText>(fields.first).controller,
          same(retained),
        );
        expect(retained.text, '7');
        expect(editor.splits, isEmpty);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
