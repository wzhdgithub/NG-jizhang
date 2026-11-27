import 'package:accounting/core/money/amount_expression.dart';
import 'package:accounting/core/money/money.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final cny = Currency('CNY', 2);

  test(
    'keypad arithmetic evaluates exact decimals and rounds only at the end',
    () {
      expect(evaluateAmount(cny, '0.1+0.2').minor, 30);
      expect(evaluateAmount(cny, '2+3×4').minor, 1400);
      expect(evaluateAmount(cny, '10−2×3+4÷2').minor, 600);
      expect(evaluateAmount(cny, '1÷3×3').minor, 100);
      expect(evaluateAmount(cny, '1÷8').minor, 13);
      expect(evaluateAmount(cny, '0−1÷8').minor, -13);
      expect(evaluateAmount(Currency('JPY', 0), '4÷3').minor, 1);
    },
  );

  test('invalid, unusable, and overflowing expressions are rejected', () {
    for (final value in [
      '1+',
      '2.×3',
      '1÷0',
      '+1',
      '2x3',
      '2 3+4',
      '2++3',
      '1.234',
    ]) {
      expect(
        () => evaluateAmount(cny, value),
        throwsFormatException,
        reason: value,
      );
    }
    expect(
      () => evaluateAmount(cny, '999999999999999999×100'),
      throwsRangeError,
    );
  });
}
