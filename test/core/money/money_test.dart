import 'package:amitas/core/money/money.dart';
import 'package:test/test.dart';

void main() {
  group('Money arithmetic & invariants', () {
    test('supports basic integer-cent arithmetic and comparisons', () {
      const a = Money.fromCents(1250);
      const b = Money.fromCents(350);

      expect(a + b, const Money.fromCents(1600));
      expect(a - b, const Money.fromCents(900));
      expect(-b, const Money.fromCents(-350));
      expect((-b).abs, b);
      expect(b * 3, const Money.fromCents(1050));
      expect(a > b, isTrue);
      expect(b < a, isTrue);
      expect(const Money.zero().isZero, isTrue);
      expect(a.isPositive, isTrue);
      expect((-a).isNegative, isTrue);
    });

    test('rejects cross-currency operations', () {
      const eur = Money.fromCents(100);
      const usd = Money.fromCents(100, currencyCode: 'USD');

      expect(() => eur + usd, throwsArgumentError);
      expect(() => eur - usd, throwsArgumentError);
      expect(() => eur.compareTo(usd), throwsArgumentError);
    });
  });

  group('Money.split', () {
    test('splits 1000 cents among 3 deterministically as [334, 333, 333]', () {
      final parts = const Money.fromCents(1000).split(3);

      expect(parts.map((m) => m.cents).toList(), [334, 333, 333]);
      expect(parts.fold<int>(0, (sum, m) => sum + m.cents), 1000);
    });

    test('splits small amounts smaller than parts count', () {
      final parts = const Money.fromCents(2).split(5);

      expect(parts.map((m) => m.cents).toList(), [1, 1, 0, 0, 0]);
      expect(parts.fold<int>(0, (sum, m) => sum + m.cents), 2);
    });

    test('splits negative amounts symmetrically (discounts)', () {
      final parts = const Money.fromCents(-1000).split(3);

      expect(parts.map((m) => m.cents).toList(), [-334, -333, -333]);
      expect(parts.fold<int>(0, (sum, m) => sum + m.cents), -1000);
    });

    test('splits zero cleanly', () {
      final parts = const Money.zero().split(4);

      expect(parts.map((m) => m.cents).toList(), [0, 0, 0, 0]);
    });

    test('rejects non-positive parts', () {
      expect(() => const Money.fromCents(100).split(0), throwsArgumentError);
      expect(() => const Money.fromCents(100).split(-2), throwsArgumentError);
    });
  });

  group('Money.splitByWeights (Hamilton largest remainder)', () {
    test('matches equal split when all weights are equal', () {
      final parts = const Money.fromCents(1000).splitByWeights([1, 1, 1]);

      expect(parts.map((m) => m.cents).toList(), [334, 333, 333]);
    });

    test('awards remainder to strictly largest fractional remainder', () {
      // 10 cents with weights [1, 2] -> exact [3.333..., 6.666...] -> [3, 7].
      final parts = const Money.fromCents(10).splitByWeights([1, 2]);

      expect(parts.map((m) => m.cents).toList(), [3, 7]);
      expect(parts.fold<int>(0, (sum, m) => sum + m.cents), 10);
    });

    test('respects tieBreakerRanks when remainders are tied', () {
      // 100 cents with weights [1, 2, 5]: exact [12.5, 25.0, 62.5].
      // Indices 0 and 2 tie with remainder 4/8.
      final defaultTie = const Money.fromCents(100).splitByWeights([1, 2, 5]);
      expect(defaultTie.map((m) => m.cents).toList(), [13, 25, 62]);

      final rotatedTie = const Money.fromCents(100).splitByWeights(
        [1, 2, 5],
        tieBreakerRanks: [1, 0, 0],
      );
      expect(rotatedTie.map((m) => m.cents).toList(), [12, 25, 63]);
    });

    test('assigns 0 cents to zero-weight slots', () {
      final parts = const Money.fromCents(10).splitByWeights([0, 1, 0, 2]);

      expect(parts.map((m) => m.cents).toList(), [0, 3, 0, 7]);
    });

    test('handles negative amounts symmetrically', () {
      final parts = const Money.fromCents(-10).splitByWeights([1, 2]);

      expect(parts.map((m) => m.cents).toList(), [-3, -7]);
    });

    test('does not overflow on very large cents and weights', () {
      const large = Money.fromCents(100000000000);
      final parts = large.splitByWeights([1000000001, 1000000001, 1000000001]);

      expect(parts.fold<int>(0, (sum, m) => sum + m.cents), large.cents);
    });

    test('rejects invalid weights', () {
      expect(
        () => const Money.fromCents(100).splitByWeights([]),
        throwsArgumentError,
      );
      expect(
        () => const Money.fromCents(100).splitByWeights([0, 0]),
        throwsArgumentError,
      );
      expect(
        () => const Money.fromCents(100).splitByWeights([1, -1]),
        throwsArgumentError,
      );
      expect(
        () => const Money.fromCents(100).splitByWeights(
          [1, 1],
          tieBreakerRanks: [0],
        ),
        throwsArgumentError,
      );
    });
  });

  group('Money.percentageByBasisPoints', () {
    test('calculates integer basis points with half-up rounding', () {
      expect(
        const Money.fromCents(1000).percentageByBasisPoints(1000),
        const Money.fromCents(100),
      );
      // 333 * 10% = 33.3 -> 33
      expect(
        const Money.fromCents(333).percentageByBasisPoints(1000),
        const Money.fromCents(33),
      );
      // 335 * 10% = 33.5 -> 34 (half-up)
      expect(
        const Money.fromCents(335).percentageByBasisPoints(1000),
        const Money.fromCents(34),
      );
      // 80,00 € * 12.5% (1250 bps) = 10,00 €
      expect(
        const Money.fromCents(8000).percentageByBasisPoints(1250),
        const Money.fromCents(1000),
      );
    });
  });

  group('Money.tryParse & format', () {
    test('parses Spanish and dot-decimal prices without floating-point drift',
        () {
      expect(Money.tryParse('12,50'), const Money.fromCents(1250));
      expect(Money.tryParse('12,50 €'), const Money.fromCents(1250));
      expect(Money.tryParse('1.234,50 €'), const Money.fromCents(123450));
      expect(Money.tryParse('1,234.50'), const Money.fromCents(123450));
      expect(Money.tryParse('19.99'), const Money.fromCents(1999));
      expect(Money.tryParse('12,5'), const Money.fromCents(1250));
      expect(Money.tryParse('15'), const Money.fromCents(1500));
      expect(Money.tryParse('-3,20 €'), const Money.fromCents(-320));
      expect(Money.tryParse('0,05'), const Money.fromCents(5));
      expect(Money.tryParse('1.250'), const Money.fromCents(125000));
      expect(Money.tryParse('1.234.567'), const Money.fromCents(123456700));
      expect(Money.tryParse('-0,00'), const Money.zero());
    });

    test('returns null on malformed inputs', () {
      expect(Money.tryParse(''), isNull);
      expect(Money.tryParse('abc'), isNull);
      expect(Money.tryParse('12,345'), isNull);
      expect(Money.tryParse('12..50'), isNull);
      expect(Money.tryParse('12.34.56'), isNull);
      expect(Money.tryParse(',50'), isNull);
      expect(Money.tryParse('--5'), isNull);
    });

    test('formats amounts in Spanish European notation', () {
      expect(const Money.zero().format(), '0,00 €');
      expect(const Money.fromCents(5).format(), '0,05 €');
      expect(const Money.fromCents(1250).format(), '12,50 €');
      expect(const Money.fromCents(-305).format(), '-3,05 €');
      expect(const Money.fromCents(123450).format(), '1.234,50 €');
      expect(const Money.fromCents(100000000).format(), '1.000.000,00 €');
      expect(
        const Money.fromCents(999, currencyCode: 'USD').format(),
        r'9,99 $',
      );
    });
  });
}
