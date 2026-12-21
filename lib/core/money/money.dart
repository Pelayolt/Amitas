import 'package:meta/meta.dart';

/// Immutable monetary Value Object storing amounts strictly as integer [cents].
///
/// Avoids floating-point rounding drift completely and guarantees penny-exact
/// splits via deterministic remainder distribution.
@immutable
final class Money implements Comparable<Money> {
  /// Creates a [Money] value from an exact integer amount in [cents].
  const Money.fromCents(
    this.cents, {
    this.currencyCode = defaultCurrency,
  }) : assert(
          currencyCode.length == 3,
          'currencyCode must be a 3-letter ISO 4217 code.',
        );

  /// Creates a zero [Money] value for [currencyCode].
  const Money.zero({this.currencyCode = defaultCurrency})
      : cents = 0,
        assert(
          currencyCode.length == 3,
          'currencyCode must be a 3-letter ISO 4217 code.',
        );

  /// Default ISO 4217 currency code used across A Mitas.
  static const String defaultCurrency = 'EUR';

  /// Basis points representing 100 % (100 bps = 1 %).
  static const int basisPointsPerHundredPercent = 10000;

  /// Exact monetary amount in minor units (cents).
  final int cents;

  /// Three-letter ISO 4217 currency code (e.g. `EUR`).
  final String currencyCode;

  /// Whether this amount is exactly zero.
  bool get isZero => cents == 0;

  /// Whether this amount is strictly greater than zero.
  bool get isPositive => cents > 0;

  /// Whether this amount is strictly less than zero.
  bool get isNegative => cents < 0;

  /// Absolute magnitude of this monetary amount.
  Money get abs => Money.fromCents(cents.abs(), currencyCode: currencyCode);

  /// Whether [other] shares the exact same [currencyCode].
  bool hasSameCurrency(Money other) => currencyCode == other.currencyCode;

  /// Parses a human-entered or OCR price string using pure integer arithmetic.
  ///
  /// Supports Spanish comma decimals (`12,50`, `1.234,50 €`), dot decimals
  /// (`12.50`, `1,234.50`), signed amounts (`-3,20`), and whole euros (`15`).
  /// Returns `null` if [input] cannot be safely parsed to exact cents.
  static Money? tryParse(
    String input, {
    String currencyCode = defaultCurrency,
  }) {
    final trimmed = input.trim();
    if (trimmed.isEmpty) return null;

    final normalizedCurrency = currencyCode.trim().toUpperCase();
    if (normalizedCurrency.length != 3) return null;

    var cleaned = trimmed
        .replaceAll('€', '')
        .replaceAll(r'$', '')
        .replaceAll('£', '')
        .replaceAll(RegExp(r'\b[A-Za-z]{3}\b'), '')
        .replaceAll(' ', '')
        .replaceAll('\u00A0', '');

    if (cleaned.isEmpty) return null;

    var sign = 1;
    if (cleaned.startsWith('-')) {
      sign = -1;
      cleaned = cleaned.substring(1);
    } else if (cleaned.startsWith('+')) {
      cleaned = cleaned.substring(1);
    }

    if (cleaned.isEmpty) return null;
    if (!RegExp(r'^[0-9.,]+$').hasMatch(cleaned)) return null;

    final lastComma = cleaned.lastIndexOf(',');
    final lastDot = cleaned.lastIndexOf('.');

    String integerPart;
    String fractionalPart;

    if (lastComma != -1 && lastDot != -1) {
      // Both separators present: the rightmost one is the decimal separator.
      final decimalIndex = lastComma > lastDot ? lastComma : lastDot;
      final decimalChar = cleaned[decimalIndex];
      final thousandsChar = decimalChar == ',' ? '.' : ',';

      final left = cleaned.substring(0, decimalIndex);
      final right = cleaned.substring(decimalIndex + 1);
      if (left.contains(decimalChar) || right.contains(thousandsChar)) {
        return null;
      }
      if (!_isValidGroupedInteger(left, thousandsChar)) return null;
      integerPart = left.replaceAll(thousandsChar, '');
      fractionalPart = right;
    } else if (lastComma != -1 || lastDot != -1) {
      final sep = lastComma != -1 ? ',' : '.';
      final parts = cleaned.split(sep);
      if (parts.length > 2) {
        // Multiple occurrences of the same separator -> thousands grouping.
        if (!_isValidGroupedInteger(cleaned, sep)) return null;
        integerPart = cleaned.replaceAll(sep, '');
        fractionalPart = '';
      } else {
        final left = parts[0];
        final right = parts[1];
        if (left.isEmpty || right.isEmpty) return null;

        if (right.length <= 2) {
          integerPart = left;
          fractionalPart = right;
        } else if (sep == '.' && right.length == 3 && left != '0') {
          // Single dot with 3 trailing digits and non-zero leading part
          // represents Spanish thousands grouping (e.g. `1.250`).
          integerPart = '$left$right';
          fractionalPart = '';
        } else {
          return null;
        }
      }
    } else {
      integerPart = cleaned;
      fractionalPart = '';
    }

    if (integerPart.isEmpty || fractionalPart.length > 2) return null;

    final wholeUnits = int.tryParse(integerPart);
    if (wholeUnits == null) return null;

    final paddedFraction = fractionalPart.padRight(2, '0');
    final fracUnits = int.tryParse(paddedFraction);
    if (fracUnits == null) return null;

    final totalCents = (wholeUnits * 100) + fracUnits;
    return Money.fromCents(
      sign * totalCents,
      currencyCode: normalizedCurrency,
    );
  }

  /// Unary negation.
  Money operator -() => Money.fromCents(-cents, currencyCode: currencyCode);

  /// Adds two [Money] amounts of the same currency.
  Money operator +(Money other) {
    _assertSameCurrency(other);
    return Money.fromCents(cents + other.cents, currencyCode: currencyCode);
  }

  /// Subtracts [other] from this [Money] amount of the same currency.
  Money operator -(Money other) {
    _assertSameCurrency(other);
    return Money.fromCents(cents - other.cents, currencyCode: currencyCode);
  }

  /// Multiplies this amount by an integer [factor].
  Money operator *(int factor) {
    return Money.fromCents(cents * factor, currencyCode: currencyCode);
  }

  /// Whether this amount is strictly less than [other].
  bool operator <(Money other) => compareTo(other) < 0;

  /// Whether this amount is less than or equal to [other].
  bool operator <=(Money other) => compareTo(other) <= 0;

  /// Whether this amount is strictly greater than [other].
  bool operator >(Money other) => compareTo(other) > 0;

  /// Whether this amount is greater than or equal to [other].
  bool operator >=(Money other) => compareTo(other) >= 0;

  @override
  int compareTo(Money other) {
    _assertSameCurrency(other);
    return cents.compareTo(other.cents);
  }

  /// Splits this amount evenly into [parts] pieces with deterministic
  /// remainder distribution so the sum always equals `this` to the cent.
  ///
  /// Example: `Money.fromCents(1000).split(3)` returns `[334, 333, 333]`.
  /// Negative amounts distribute remainders symmetrically
  /// (`[-334, -333, -333]`).
  List<Money> split(int parts) {
    if (parts <= 0) {
      throw ArgumentError.value(parts, 'parts', 'Must be strictly positive.');
    }

    final base = cents ~/ parts;
    final remainder = cents.remainder(parts);
    final absRemainder = remainder.abs();
    final step = remainder.sign;

    return List<Money>.generate(
      parts,
      (index) => Money.fromCents(
        index < absRemainder ? base + step : base,
        currencyCode: currencyCode,
      ),
      growable: false,
    );
  }

  /// Splits this amount proportionally according to non-negative integer
  /// [weights] using Hamilton's Largest Remainder Method in pure integer math.
  ///
  /// Guarantees that:
  /// - Zero-weight slots receive `0`.
  /// - Every part stays within less than 1 cent of its exact rational value.
  /// - The sum of all returned parts equals `this` to the exact cent.
  ///
  /// An optional [tieBreakerRanks] list (same length as [weights]) breaks equal
  /// remainder ties by preferring smaller rank values first (falling back to
  /// index order). This allows callers to rotate remainder cents fairly across
  /// multiple shared items.
  List<Money> splitByWeights(
    List<int> weights, {
    List<int>? tieBreakerRanks,
  }) {
    if (weights.isEmpty) {
      throw ArgumentError.value(weights, 'weights', 'Must not be empty.');
    }
    if (tieBreakerRanks != null && tieBreakerRanks.length != weights.length) {
      throw ArgumentError(
        'tieBreakerRanks length must match weights length.',
      );
    }

    var totalWeight = BigInt.zero;
    for (final weight in weights) {
      if (weight < 0) {
        throw ArgumentError.value(
          weights,
          'weights',
          'All weights must be non-negative.',
        );
      }
      totalWeight += BigInt.from(weight);
    }
    if (totalWeight <= BigInt.zero) {
      throw ArgumentError.value(
        weights,
        'weights',
        'At least one weight must be strictly positive.',
      );
    }

    if (cents == 0) {
      return List<Money>.filled(
        weights.length,
        Money.zero(currencyCode: currencyCode),
      );
    }

    final sign = cents.sign;
    final absCents = BigInt.from(cents.abs());
    final quotients = List<int>.filled(weights.length, 0);
    final remainders = List<BigInt>.filled(weights.length, BigInt.zero);

    var distributed = 0;
    final eligibleIndices = <int>[];

    for (var i = 0; i < weights.length; i++) {
      final weight = weights[i];
      if (weight == 0) continue;

      final numerator = absCents * BigInt.from(weight);
      final quotient = (numerator ~/ totalWeight).toInt();
      final remainder = numerator % totalWeight;

      quotients[i] = quotient;
      remainders[i] = remainder;
      distributed += quotient;
      eligibleIndices.add(i);
    }

    final leftover = cents.abs() - distributed;

    if (leftover > 0) {
      eligibleIndices.sort((a, b) {
        final remCmp = remainders[b].compareTo(remainders[a]);
        if (remCmp != 0) return remCmp;
        if (tieBreakerRanks != null) {
          final rankCmp = tieBreakerRanks[a].compareTo(tieBreakerRanks[b]);
          if (rankCmp != 0) return rankCmp;
        }
        return a.compareTo(b);
      });

      for (var i = 0; i < leftover; i++) {
        quotients[eligibleIndices[i]] += 1;
      }
    }

    return List<Money>.generate(
      weights.length,
      (index) => Money.fromCents(
        sign * quotients[index],
        currencyCode: currencyCode,
      ),
      growable: false,
    );
  }

  /// Computes a percentage of this amount using integer [basisPoints]
  /// (`100` bps = `1 %`, `1000` bps = `10 %`, `1250` bps = `12.5 %`)
  /// with half-up integer rounding and zero floating-point operations.
  Money percentageByBasisPoints(int basisPoints) {
    if (cents == 0 || basisPoints == 0) {
      return Money.zero(currencyCode: currencyCode);
    }
    final sign = cents.sign * basisPoints.sign;
    final absResult =
        (BigInt.from(cents.abs()) * BigInt.from(basisPoints.abs()) +
                BigInt.from(basisPointsPerHundredPercent ~/ 2)) ~/
            BigInt.from(basisPointsPerHundredPercent);
    return Money.fromCents(
      sign * absResult.toInt(),
      currencyCode: currencyCode,
    );
  }

  /// Formats this amount as a localized string using pure integer digits.
  ///
  /// Defaults to Spanish European formatting (e.g. `1.234,50 €`).
  String format({
    String decimalSeparator = ',',
    String thousandsSeparator = '.',
    String? symbol,
  }) {
    final absCents = cents.abs();
    final wholePart = (absCents ~/ 100).toString();
    final fracPart = (absCents % 100).toString().padLeft(2, '0');
    final groupedWhole = _groupThousands(wholePart, thousandsSeparator);
    final signPrefix = cents < 0 ? '-' : '';
    final resolvedSymbol = symbol ?? _defaultSymbol(currencyCode);

    return '$signPrefix$groupedWhole$decimalSeparator$fracPart $resolvedSymbol';
  }

  void _assertSameCurrency(Money other) {
    if (currencyCode != other.currencyCode) {
      throw ArgumentError(
        'Currency mismatch: cannot combine $currencyCode with '
        '${other.currencyCode}.',
      );
    }
  }

  static bool _isValidGroupedInteger(String value, String separator) {
    final groups = value.split(separator);
    if (groups.isEmpty) return false;
    if (groups.first.isEmpty || groups.first.length > 3) return false;
    for (var i = 1; i < groups.length; i++) {
      if (groups[i].length != 3) return false;
    }
    return true;
  }

  static String _groupThousands(String digits, String separator) {
    if (separator.isEmpty || digits.length <= 3) return digits;
    final buffer = StringBuffer();
    final remainder = digits.length % 3;
    if (remainder > 0) {
      buffer.write(digits.substring(0, remainder));
      if (digits.length > remainder) {
        buffer.write(separator);
      }
    }
    for (var i = remainder; i < digits.length; i += 3) {
      buffer.write(digits.substring(i, i + 3));
      if (i + 3 < digits.length) {
        buffer.write(separator);
      }
    }
    return buffer.toString();
  }

  static String _defaultSymbol(String code) => switch (code) {
        'EUR' => '€',
        'USD' => r'$',
        'GBP' => '£',
        _ => code,
      };

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is Money &&
        other.cents == cents &&
        other.currencyCode == currencyCode;
  }

  @override
  int get hashCode => Object.hash(cents, currencyCode);

  @override
  String toString() => 'Money($cents $currencyCode)';
}
