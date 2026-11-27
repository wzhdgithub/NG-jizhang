import 'package:accounting/core/money/money.dart';
import 'package:accounting/features/ledger/presentation/ledger_format.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('local date input works without Intl date initialization and rejects rollovers', () {
    final date = DateTime(2024, 2, 29, 9, 30);
    expect(ledgerDate(date), '2024-02-29 09:30');
    expect(ledgerDay(date), '2024-02-29');
    expect(parseLedgerDate(' 2024-02-29 09:30 '), date);
    for (final value in [
      '2023-02-29 09:30',
      '2024-01-01 24:00',
      '2024-01-01 09:00Z',
    ]) {
      expect(
        () => parseLedgerDate(value),
        throwsFormatException,
        reason: value,
      );
    }
  });

  test(
    'currency display keeps full integer precision across locale formatting',
    () {
      final cny = Currency('CNY', 2);
      expect(
        ledgerMoney(cny, BigInt.parse('-922337203685477580705'), 'zh'),
        '−¥9,223,372,036,854,775,807.05',
      );
      expect(
        ledgerMoney(
          Currency('JPY', 0),
          BigInt.from(3200),
          'en',
          positiveSign: true,
        ),
        '+JPY 3,200',
      );
    },
  );
}
