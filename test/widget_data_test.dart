import 'package:accounting/core/database/ledger_database.dart';
import 'package:accounting/core/money/money.dart';
import 'package:accounting/features/desktop_widgets/application/widget_data.dart';
import 'package:accounting/features/ledger/domain/insight_models.dart';
import 'package:accounting/features/ledger/domain/ledger.dart';
import 'package:accounting/features/ledger/data/drift_ledger_repository.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/ledger_fixture.dart';

void main() {
  late LedgerDatabase db;
  late LedgerFixture fixture;
  final now = DateTime(2026, 12, 5, 14);

  setUp(() async {
    db = LedgerDatabase(NativeDatabase.memory());
    fixture = await LedgerFixture.create(db);
  });

  tearDown(() => db.close());

  test(
    'all data widgets use settled ledger facts and exact minor units',
    () async {
      final f = fixture;
      final repository = f.repo;
      final prior = civilShift(now, -1).add(const Duration(hours: 12));
      await f.post(
        CashFlow.income(LedgerFixture.amount(f.cash, 100000), [
          LedgerFixture.split(f.salary, 100000),
        ]),
        occurredAt: prior,
      );
      final expense = await f.post(f.expense(9000), occurredAt: now);
      await f.post(
        CashFlow.expense(LedgerFixture.amount(f.cash, 3000), [
          LedgerFixture.split(f.travel, 3000),
        ]),
        occurredAt: prior,
      );
      final other = await repository.createAccount(
        bookId: f.book.id,
        name: 'QA savings',
        currency: f.book.currency,
        kind: AccountKind.asset,
      );
      await f.post(
        Transfer(
          from: LedgerFixture.amount(f.cash, 12000),
          to: LedgerFixture.amount(other, 12000),
        ),
        occurredAt: now,
      );
      await repository.saveBudget(
        bookId: f.book.id,
        categoryId: null,
        range: (start: DateTime(2026, 12), end: DateTime(2027)),
        minor: 40000,
        monthly: true,
        rollover: false,
      );
      final configs = {
        for (final kind in widgetKinds)
          kind: <String, Object?>{
            'kind': kind,
            'book': f.book.id,
            if (kind == 'goal') ...{
              'wallet': other.id,
              'target': '20000',
              'goal': 'QA goal',
            },
          },
      };
      final result = await WidgetData(db, repository, now, 'en').batch(configs);
      expect(result.keys, unorderedEquals(widgetKinds));
      expect(result['quick'], isEmpty);
      expect(result['capture'], isEmpty);
      expect(result['tools'], isEmpty);
      expect(result['today']!['value'], '9000');
      expect(result['today']!['subtitle'], '2 bills today');
      final metrics = result['monthly']!['metrics'] as List<WidgetJson>;
      expect(metrics.map((metric) => metric['value']), [
        '100000',
        '12000',
        '88000',
      ]);
      expect(result['budget']!['value'], '28000');
      expect(result['budget']!['progress'], closeTo(.30, .0001));
      expect(result['diary']!['headline'], '2 days');
      expect(result['diary']!['status'], 'Logged today');
      expect(result['trend']!['value'], '12000');
      expect(result['assets']!['value'], '88000');
      expect(
        (result['categories']!['slices'] as List<WidgetJson>).first['share'],
        .75,
      );
      expect(
        (result['recent']!['rows'] as List<WidgetJson>).map((row) => row['id']),
        contains(expense.id),
      );
      expect(result['goal']!['value'], '12000');
      expect(result['goal']!['secondary'], '8000');
      expect(result['goal']!['progress'], .6);

      final tomorrow = civilShift(now, 1);
      final changed = await WidgetData(
        db,
        repository,
        tomorrow,
        'en',
      ).batch(configs);
      expect(changed['today']!['value'], '0');
      expect(changed['diary']!['subtitle'], '2-day streak');
      expect(changed['diary']!['status'], 'Ready to log today');

      final refund = await f.post(
        Refund(expense.id, [LedgerFixture.split(f.food, 1500)]),
        occurredAt: now.add(const Duration(minutes: 1)),
      );
      final refunded = await WidgetData(
        db,
        repository,
        now,
        'en',
      ).batch(configs);
      expect(refunded['today']!['value'], '7500');
      expect(refunded['budget']!['value'], '29500');
      await repository.delete(refund.id, expectedVersion: refund.version);
      final restored = await WidgetData(
        db,
        repository,
        now,
        'en',
      ).batch(configs);
      expect(restored['today']!['value'], '9000');
      expect(restored['budget']!['value'], '28000');
    },
  );

  test(
    'instances isolate books, reject an invalid scope and never mix currencies',
    () async {
      final f = fixture;
      await f.post(f.expense(1000), occurredAt: now);
      final usd = Currency('USD', 2);
      final other = await f.repo.createBook('Synthetic USD', usd);
      await LedgerFixture.create(db);
      final data = await WidgetData(db, f.repo, now, 'en').batch({
        '1': {'kind': 'today', 'book': f.book.id},
        '2': {'kind': 'today', 'book': other.id},
        '3': {'kind': 'today', 'currency': 'USD'},
        '4': {'kind': 'today', 'book': 'deleted'},
        '5': {'kind': 'today', 'currency': 'EUR'},
        '6': {'kind': 'goal', 'book': f.book.id},
      });
      expect(data['1']!['value'], '1000');
      expect(data['2']!['value'], '0');
      expect(data['2']!['currency'], 'USD');
      expect(data['3']!['value'], '0');
      expect(data['4']!['empty'], contains('Book unavailable'));
      expect(data['5']!['empty'], contains('Currency unavailable'));
      expect(data['6']!['empty'], contains('link a savings account'));

      final wallet = await f.repo.createAccount(
        bookId: other.id,
        name: 'QA USD cash',
        currency: usd,
        kind: AccountKind.asset,
      );
      final category = await f.repo.createCategory(
        bookId: other.id,
        name: 'QA USD food',
        kind: CategoryKind.expense,
      );
      await f.repo.post(
        bookId: other.id,
        occurredAt: civilShift(now, -1),
        draft: CashFlow.expense(LedgerFixture.amount(wallet, 1500), [
          LedgerFixture.split(category, 1500),
        ]),
      );
      final mixed = await WidgetData(db, f.repo, now, 'en').batch({
        'recent': {'kind': 'recent'},
        'diary': {'kind': 'diary'},
        'summary': {'kind': 'monthly', 'currency': 'USD'},
      });
      expect(
        (mixed['recent']!['rows'] as List<WidgetJson>).map(
          (row) => row['currency'],
        ),
        ['CNY', 'USD'],
      );
      expect(mixed['diary']!['headline'], '2 days');
      expect(
        (mixed['summary']!['metrics'] as List<WidgetJson>)[1]['value'],
        '1500',
      );
    },
  );
}
