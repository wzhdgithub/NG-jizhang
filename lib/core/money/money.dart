/// Currency scale is part of the amount contract and immutable once stored.
final class Currency {
  Currency(this.code, this.scale) {
    if (code.length != 3 ||
        !RegExp(r'^[A-Z]{3}$').hasMatch(code) ||
        scale < 0 ||
        scale > 6) {
      throw ArgumentError('Invalid currency code or minor-unit scale');
    }
  }

  final String code;
  final int scale;
  BigInt get factor => BigInt.from(10).pow(scale);

  @override
  bool operator ==(Object other) =>
      other is Currency && code == other.code && scale == other.scale;

  @override
  int get hashCode => Object.hash(code, scale);
}

/// The symmetric signed range of an SQLite INTEGER allows exact negation.
final sqliteMaxMinor = BigInt.parse('9223372036854775807');

int checkedMinor(BigInt value) {
  if (value.abs() > sqliteMaxMinor) {
    throw RangeError('Amount exceeds the SQLite integer range');
  }
  return value.toInt();
}

final class Money {
  Money(this.currency, this.minor) {
    checkedMinor(BigInt.from(minor));
  }

  factory Money.parse(Currency currency, String text) {
    final match = RegExp(r'^([+-]?)(\d+)(?:\.(\d+))?$').firstMatch(text);
    if (match == null || match.end != text.length) {
      throw const FormatException('Expected a plain decimal amount');
    }
    final decimals = match[3] ?? '';
    if (decimals.length > currency.scale) {
      throw const FormatException('Amount has too many fractional digits');
    }
    final magnitude =
        BigInt.parse(match[2]!) * currency.factor +
        (decimals.isEmpty
            ? BigInt.zero
            : BigInt.parse(decimals.padRight(currency.scale, '0')));
    return Money(
      currency,
      checkedMinor(match[1] == '-' ? -magnitude : magnitude),
    );
  }

  final Currency currency;
  final int minor;

  String toDecimal() {
    final value = BigInt.from(minor).abs();
    final whole = value ~/ currency.factor;
    final fraction = (value % currency.factor).toString().padLeft(
      currency.scale,
      '0',
    );
    final sign = minor < 0 ? '-' : '';
    return currency.scale == 0 ? '$sign$whole' : '$sign$whole.$fraction';
  }

  @override
  bool operator ==(Object other) =>
      other is Money && currency == other.currency && minor == other.minor;

  @override
  int get hashCode => Object.hash(currency, minor);
}

/// Rounds a rational to the nearest integer, with ties away from zero.
BigInt roundRatio(BigInt numerator, BigInt denominator) {
  if (denominator <= BigInt.zero) {
    throw ArgumentError('Expected a positive denominator');
  }
  final magnitude = numerator.abs();
  final rounded = (magnitude + (denominator ~/ BigInt.two)) ~/ denominator;
  return numerator.isNegative ? -rounded : rounded;
}

/// Units of the destination currency per one major unit of the source currency.
final class ExchangeRate {
  factory ExchangeRate(BigInt numerator, BigInt denominator) {
    if (numerator <= BigInt.zero || denominator <= BigInt.zero) {
      throw ArgumentError('Exchange rates must be positive');
    }
    final divisor = numerator.gcd(denominator);
    return ExchangeRate._(numerator ~/ divisor, denominator ~/ divisor);
  }

  factory ExchangeRate.parse(String text) {
    final match = RegExp(r'^(\d+)(?:\.(\d+))?$').firstMatch(text);
    if (match == null || match.end != text.length) {
      throw const FormatException('Expected a plain decimal exchange rate');
    }
    final digits = match[2] ?? '';
    return ExchangeRate(
      BigInt.parse("${match[1]}$digits"),
      BigInt.from(10).pow(digits.length),
    );
  }

  const ExchangeRate._(this.numerator, this.denominator);

  static final identity = ExchangeRate._(BigInt.one, BigInt.one);
  final BigInt numerator;
  final BigInt denominator;

  Money convert(Money source, Currency target) => Money(
    target,
    checkedMinor(
      roundRatio(
        BigInt.from(source.minor) * numerator * target.factor,
        denominator * source.currency.factor,
      ),
    ),
  );

  @override
  bool operator ==(Object other) =>
      other is ExchangeRate &&
      numerator == other.numerator &&
      denominator == other.denominator;

  @override
  int get hashCode => Object.hash(numerator, denominator);
}
