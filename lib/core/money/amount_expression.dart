import 'package:accounting/core/money/money.dart';

/// Keypad arithmetic keeps an exact fraction until the final currency rounding.
Money evaluateAmount(Currency currency, String expression) {
  if (expression.length > 80) {
    throw const FormatException('Expression is too long');
  }
  if (!expression.contains(RegExp('[+−×÷]'))) {
    return Money.parse(currency, expression);
  }

  final input = RegExp(r'\d+(?:\.\d+)?|[+−×÷]')
      .allMatches(expression)
      .map((match) => match[0]!)
      .toList();
  if (input.isEmpty || input.join() != expression || input.length.isEven) {
    throw const FormatException('Incomplete expression');
  }

  _Fraction number(int index) => _Fraction.decimal(input[index]);
  var total = _Fraction(BigInt.zero, BigInt.one);
  var term = number(0);
  var add = true;
  for (var index = 1; index < input.length; index += 2) {
    final next = number(index + 1);
    switch (input[index]) {
      case '+':
      case '−':
        total = total + (add ? term : -term);
        term = next;
        add = input[index] == '+';
      case '×':
        term = term * next;
      case '÷':
        term = term / next;
      default:
        throw const FormatException('Invalid operator');
    }
  }
  total = total + (add ? term : -term);
  return Money(
    currency,
    checkedMinor(
      roundRatio(total.numerator * currency.factor, total.denominator),
    ),
  );
}

final class _Fraction {
  _Fraction(this.numerator, this.denominator);

  factory _Fraction.decimal(String value) {
    final digits = value.split('.');
    if (!RegExp(r'^\d+(?:\.\d+)?$').hasMatch(value)) {
      throw const FormatException('Expected a number');
    }
    return _Fraction(
      BigInt.parse(digits.join()),
      BigInt.from(10).pow(digits.length == 1 ? 0 : digits[1].length),
    );
  }

  final BigInt numerator;
  final BigInt denominator;

  _Fraction operator -() => _Fraction(-numerator, denominator);
  _Fraction operator +(_Fraction other) => _Fraction(
    numerator * other.denominator + other.numerator * denominator,
    denominator * other.denominator,
  );
  _Fraction operator *(_Fraction other) =>
      _Fraction(numerator * other.numerator, denominator * other.denominator);
  _Fraction operator /(_Fraction other) {
    if (other.numerator == BigInt.zero) {
      throw const FormatException('Division by zero');
    }
    return _Fraction(
      numerator * other.denominator,
      denominator * other.numerator,
    );
  }
}
