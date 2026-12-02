import 'package:accounting/app/theme/app_theme.dart';
import 'package:accounting/core/money/money.dart';
import 'package:accounting/features/ledger/domain/insight_models.dart';
import 'package:accounting/features/ledger/presentation/report_charts.dart';
import 'package:accounting/features/security/presentation/privacy_scope.dart';
import 'package:accounting/l10n/generated/app_localizations.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'trend scrubs in place, restores on cancel and hides immediately',
    (tester) async {
      final conceal = ValueNotifier(false);
      final scroll = ScrollController();
      addTearDown(conceal.dispose);
      addTearDown(scroll.dispose);
      TrendPoint point(int day) => (
        range: (
          start: DateTime(2026, 12, day),
          end: DateTime(2026, 12, day + 1),
        ),
        flow: (income: BigInt.from(day * 100), expense: BigInt.from(day * 300)),
        netAssets: BigInt.zero,
      );
      final points = [point(1), point(2), point(3)];
      await tester.pumpWidget(
        ProviderScope(
          child: WidgetsApp(
            color: AppTheme.seed,
            locale: const Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            pageRouteBuilder: <T>(settings, builder) => PageRouteBuilder<T>(
              settings: settings,
              pageBuilder: (context, _, _) => builder(context),
            ),
            builder: (_, child) => AppTheme(child: child!),
            home: ValueListenableBuilder(
              valueListenable: conceal,
              builder: (_, hidden, _) => AmountPrivacy(
                hidden: hidden,
                child: SingleChildScrollView(
                  controller: scroll,
                  child: Column(
                    children: [
                      ReportTrend(
                        currency: Currency('CNY', 2),
                        points: points,
                        onDrill: (_, _) {},
                      ),
                      const SizedBox(height: 700),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final chart = find.byType(LineChart);
      double marker() => tester
          .widget<LineChart>(chart)
          .data
          .extraLinesData
          .verticalLines
          .single
          .x;
      expect(marker(), 2);

      final frame = tester.getRect(chart);
      final start = Offset(frame.right - 20, frame.center.dy);
      final drag = await tester.startGesture(start);
      await drag.moveTo(Offset(frame.left + 20, start.dy));
      await drag.moveBy(const Offset(-8, 0));
      await tester.pump();
      expect(marker(), 0);
      expect(scroll.offset, 0);
      await drag.cancel();
      await tester.pumpAndSettle();
      expect(marker(), 2);

      await tester.drag(chart, const Offset(0, -90));
      await tester.pumpAndSettle();
      expect(scroll.offset, greaterThan(0));
      conceal.value = true;
      await tester.pump();
      expect(chart, findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}
