import 'package:accounting/app/bootstrap/app.dart';
import 'package:accounting/app/theme/visual_settings.dart';
import 'package:accounting/features/ledger/application/insight_view_models.dart';
import 'package:accounting/features/ledger/application/ledger_view_models.dart';
import 'package:accounting/features/ledger/data/drift_ledger_repository.dart';
import 'package:accounting/features/ledger/domain/ledger.dart';
import 'package:accounting/features/ledger/domain/ledger_management.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/ledger_fixture.dart';

void main() {
  testWidgets(
    'dashboard lazily renders rows and returns to the top on paging',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 740);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      const id = 'synthetic-ledger';
      final totals = (income: BigInt.zero, expense: BigInt.zero);
      final at = DateTime(2026, 12, 1, 11);
      TransactionSummary row(int index) => (
        cursor: (id: 'synthetic-$index', occurredAt: at),
        version: 'version-$index',
        kind: TransactionKind.expense,
        memo: 'Synthetic entry $index',
        accountId: null,
        categoryId: null,
        amount: null,
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            deviceAppearanceProvider.overrideWith(
              (ref) async => (accent: null, lowMemory: true),
            ),
            ledgerCatalogProvider.overrideWith(
              (ref, locale) async => (
                book: (
                  id: id,
                  name: 'Synthetic ledger',
                  currency: LedgerFixture.cny,
                ),
                accounts: const <Account>[],
                categories: const <String, Category>{},
                categoryProfiles: const <String, CategoryProfile>{},
                walletProfiles: const <String, WalletProfile>{},
              ),
            ),
            ledgerMonthProvider.overrideWith((ref, book) async => totals),
            budgetsProvider.overrideWith((ref, book) async => []),
            ledgerActivityProvider.overrideWith(
              (ref, query) async => (
                entries: [
                  if (query.before == null)
                    for (var i = 1; i <= ledgerPageSize + 1; i++) row(i)
                  else
                    row(ledgerPageSize + 1),
                ],
                totals: {DateTime(2026, 12, 1): totals},
              ),
            ),
          ],
          child: const AccountingApp(locale: Locale('zh')),
        ),
      );
      await tester.pumpAndSettle();
      const last = ledgerPageSize;
      expect(find.text('Synthetic entry 1'), findsOneWidget);
      expect(find.text('Synthetic entry $last'), findsNothing);

      final scroll = find.byType(Scrollable).first;
      final next = find.text('下一页');
      await tester.scrollUntilVisible(next, 356, scrollable: scroll);
      await tester.pumpAndSettle();
      await tester.tap(next);
      await tester.pumpAndSettle();
      expect(tester.state<ScrollableState>(scroll).position.pixels, 0);
      expect(find.text('Synthetic entry ${last + 1}'), findsOneWidget);

      final previous = find.text('上一页');
      await tester.scrollUntilVisible(previous, 250, scrollable: scroll);
      await tester.pumpAndSettle();
      await tester.tap(previous);
      await tester.pumpAndSettle();
      expect(tester.state<ScrollableState>(scroll).position.pixels, 0);
      expect(find.text('Synthetic entry 1'), findsOneWidget);
    },
  );
}
