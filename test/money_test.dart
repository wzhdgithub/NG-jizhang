import 'package:accounting/core/money/money.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final cny = Currency('CNY', 2);
  final jpy = Currency('JPY', 0);
  final kwd = Currency('KWD', 3);

  test('decimal amounts honor the exact scale and reject excess digits', () {
    expect(Money.parse(cny, '1.2').minor, 120);
    expect(Money.parse(cny, '-0.01').toDecimal(), '-0.01');
    expect(Money.parse(jpy, '42').toDecimal(), '42');
    expect(Money.parse(kwd, '0.001').minor, 1);
    expect(() => Money.parse(cny, '0.001'), throwsFormatException);
    expect(() => Money.parse(jpy, '3.0'), throwsFormatException);
    expect(() => Money.parse(cny, '1e3'), throwsFormatException);
    expect(() => Money.parse(cny, '2\n'), throwsFormatException);
    expect(() => Currency('usd', 2), throwsArgumentError);
  });

  test('bounds are checked before converting BigInt to SQLite INTEGER', () {
    expect(Money.parse(cny, '92233720368547758.07').minor, 9223372036854775807);
    expect(
      Money.parse(cny, '-92233720368547758.07').minor,
      -9223372036854775807,
    );
    expect(() => Money.parse(cny, '92233720368547758.08'), throwsRangeError);
    expect(() => Money(cny, -9223372036854775808), throwsRangeError);
  });

  test(
    'rational FX honors both currency scales and rounds ties away from zero',
    () {
      final rate = ExchangeRate.parse('0.005');
      expect(rate, ExchangeRate.parse('0.00500'));
      expect(rate.convert(Money(jpy, 1), cny).minor, 1);
      expect(rate.convert(Money(jpy, -1), cny).minor, -1);
      expect(rate.convert(Money(jpy, 3), cny).minor, 2);
      expect(ExchangeRate.parse('0.2').convert(Money(cny, 3), kwd).minor, 6);
      expect(() => ExchangeRate.parse('0.00'), throwsArgumentError);
      expect(() => ExchangeRate.parse('NaN'), throwsFormatException);
      expect(
        () =>
            ExchangeRate.parse('2')
                .convert(Money(cny, 9223372036854775807), cny),
        throwsRangeError,
      );
    },
  );

  test('FX uses arbitrarily wide intermediate products before rounding', () {
    final raw = Money(cny, 9223372036854775807);
    final divisor = BigInt.parse('1234567890123456789012345678901');
    final rate = ExchangeRate(divisor - BigInt.one, divisor);
    expect(rate.convert(raw, cny), raw);
  });
}
