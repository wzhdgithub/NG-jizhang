import 'package:accounting/features/ledger/presentation/activity_list.dart';
import 'package:accounting/features/security/presentation/privacy_scope.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'activity reconciles rapid list updates and clears hidden exits',
    (tester) async {
      var presses = 0;

      Future<void> display(
        List<String> items, {
        bool hidden = false,
        bool reduced = false,
      }) => tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: MediaQuery(
            data: MediaQueryData(
              size: const Size(800, 600),
              disableAnimations: reduced,
            ),
            child: AmountPrivacy(
              hidden: hidden,
              child: CustomScrollView(
                slivers: [
                  ActivityList(
                    items: items,
                    identity: (item) => item,
                    row: (context, _, item) => GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => presses++,
                      child: SizedBox(
                        height: 48,
                        child: Text(
                          AmountPrivacy.hides(context) ? 'masked-$item' : item,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      await display(['Synthetic A', 'Synthetic B', 'Synthetic C']);
      await tester.pumpAndSettle();
      await display(['Synthetic C', 'Synthetic A', 'Synthetic D']);
      final removed = find.text('Synthetic B');
      expect(removed, findsOneWidget);
      await tester.tap(removed, warnIfMissed: false);
      expect(presses, 0);

      await tester.pump(const Duration(milliseconds: 40));
      await display([
        'Synthetic D',
        'Synthetic B',
        'Synthetic C',
      ], hidden: true);
      expect(removed, findsNothing);
      expect(find.text('Synthetic A'), findsNothing);
      expect(find.text('masked-Synthetic A'), findsNothing);
      final d = find.text('masked-Synthetic D');
      final b = find.text('masked-Synthetic B');
      final c = find.text('masked-Synthetic C');
      expect(tester.getTopLeft(d).dy, lessThan(tester.getTopLeft(b).dy));
      expect(tester.getTopLeft(b).dy, lessThan(tester.getTopLeft(c).dy));

      await display(['Synthetic C'], hidden: true, reduced: true);
      expect(d, findsNothing);
      expect(b, findsNothing);
      expect(c, findsOneWidget);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );
}
