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
import 'package:accounting/features/ledger/presentation/entry_split_form.dart';
import 'package:accounting/l10n/generated/app_localizations.dart';
import 'package:drift/native.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/ledger_fixture.dart';

void main() {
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
