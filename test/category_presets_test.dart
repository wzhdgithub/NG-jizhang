import 'package:accounting/core/database/ledger_database.dart';
import 'package:accounting/core/money/money.dart';
import 'package:accounting/features/ledger/application/category_presets.dart';
import 'package:accounting/features/ledger/application/ledger_view_models.dart';
import 'package:accounting/features/ledger/data/drift_ledger_repository.dart';
import 'package:accounting/features/ledger/domain/ledger.dart';
import 'package:accounting/features/ledger/domain/ledger_management.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/ledger_fixture.dart';

void main() {
  late LedgerDatabase database;
  late DriftLedgerRepository repository;

  setUp(() {
    database = LedgerDatabase(NativeDatabase.memory());
    repository = DriftLedgerRepository(database);
  });
  tearDown(() => database.close());

  test(
    'a new ledger starts with ordered, decorated two-level presets',
    () async {
      final catalog = await repository.openCatalog(defaultCatalog('zh'));
      final profiles = catalog.categoryProfiles.values;
      final roots = profiles.where((item) => item.parentId == null);
      final spending = roots.where(
        (item) => item.category.kind == CategoryKind.expense,
      );
      final income = roots.where(
        (item) => item.category.kind == CategoryKind.income,
      );
      expect(spending, hasLength(12));
      expect(income, hasLength(6));
      expect(profiles.where((item) => item.parentId != null), hasLength(44));
      expect(spending.take(4).map((item) => item.category.name), [
        '餐饮',
        '交通',
        '购物',
        '居住',
      ]);
      final housing = spending.singleWhere(
        (item) => item.category.name == '居住',
      );
      expect(housing.decoration.symbol, LedgerSymbol.home);
      expect(
        profiles
            .where((item) => item.parentId == housing.category.id)
            .map((item) => item.category.name),
        ['房租', '水电燃气', '物业费', '维修'],
      );
      expect(await repository.list(catalog.book.id), isEmpty);
      expect(
        await repository.addCategoryPresets(
          catalog.book.id,
          defaultCategoryPresets('en'),
        ),
        0,
      );
    },
  );

  test('supplementing preserves hidden, archived and custom categories and original splits', () async {
    final fixture = await LedgerFixture.create(database);
    final id = fixture.book.id;
    const presetTint = (symbol: LedgerSymbol.person, tint: LedgerTint.gray);
    Future<CategoryProfile> existing(
      String name, {
      String? parentId,
      bool hidden = false,
      bool archived = false,
    }) => repository.saveCategory(
      bookId: id,
      name: name,
      kind: CategoryKind.expense,
      parentId: parentId,
      position: 7,
      hidden: hidden,
      archived: archived,
      decoration: presetTint,
    );
    final food = await existing('Dining');
    final oldBreakfast = await existing(
      'Breakfast',
      parentId: food.category.id,
      archived: true,
    );
    final hospital = await existing('医疗健康', hidden: true);
    final custom = await existing('自定义工作室');
    await existing('水电燃气', parentId: custom.category.id);
    final posted = await repository.post(
      bookId: id,
      occurredAt: LedgerFixture.at,
      draft: CashFlow.expense(
        AccountAmount(fixture.cash.id, Money(LedgerFixture.cny, 580)),
        [(categoryId: food.category.id, minor: 580)],
      ),
    );
    final before = await repository.catalogForBook(id);
    await repository.openCatalog(defaultCatalog('zh'));
    expect(
      (await repository.catalogForBook(id)).categoryProfiles,
      before.categoryProfiles,
    );

    final counts = await Future.wait([
      repository.addCategoryPresets(id, defaultCategoryPresets('zh')),
      repository.addCategoryPresets(id, defaultCategoryPresets('zh')),
    ]);
    expect(counts, [56, 0]);
    final updated = await repository.catalogForBook(id);
    for (final entry in before.categoryProfiles.entries) {
      expect(updated.categoryProfiles[entry.key], entry.value);
    }
    final profiles = updated.categoryProfiles.values;
    expect(
      profiles.where((item) => item.parentId == hospital.category.id),
      isEmpty,
    );
    expect(profiles.where((item) => item.category.name == '早餐'), isEmpty);
    expect(
      profiles.where((item) => item.category.name == '水电燃气'),
      hasLength(2),
    );
    expect(
      profiles.where((item) => item.category.name == '午餐').single.parentId,
      food.category.id,
    );
    expect(
      updated.categoryProfiles[oldBreakfast.category.id]!.archived,
      isTrue,
    );
    final restored = await repository.find(posted.id);
    expect(restored!.version, posted.version);
    expect(restored.plan.allocations, posted.plan.allocations);
    expect(
      await repository.addCategoryPresets(id, defaultCategoryPresets('en')),
      0,
    );
    expect(await repository.checkIntegrity(), isEmpty);
  });

  test('an insertion failure rolls back the entire preset import', () async {
    final book = await repository.createBook(
      'Synthetic ledger',
      LedgerFixture.cny,
    );
    await database.customStatement("""
      CREATE TRIGGER reject_parking BEFORE INSERT ON categories WHEN NEW.name = '停车'
      BEGIN SELECT RAISE(ABORT, 'test fault'); END
      """);
    await expectLater(
      repository.addCategoryPresets(book.id, defaultCategoryPresets('zh')),
      throwsA(anything),
    );
    expect(await repository.categoryProfiles(book.id), isEmpty);
    await database.customStatement('DROP TRIGGER reject_parking');
    expect(
      await repository.addCategoryPresets(
        book.id,
        defaultCategoryPresets('zh'),
      ),
      62,
    );
  });
}
