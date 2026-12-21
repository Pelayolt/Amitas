import 'package:amitas/core/money/money.dart';
import 'package:meta/meta.dart';

/// Classifies a [BillAdjustment] as either a positive tip or a negative
/// discount.
enum AdjustmentKind {
  /// Adds a positive amount to the bill total.
  tip,

  /// Subtracts an amount from the bill total.
  discount,
}

/// Sealed value object representing a bill-level tip or discount.
///
/// Supports both integer basis-point percentages and fixed cent amounts
/// without using floating-point arithmetic.
@immutable
sealed class BillAdjustment {
  /// Creates a [BillAdjustment] of the given [kind].
  const BillAdjustment({required this.kind});

  /// Whether this adjustment adds ([AdjustmentKind.tip]) or subtracts
  /// ([AdjustmentKind.discount]).
  final AdjustmentKind kind;

  /// Resolves the exact signed adjustment amount relative to [baseAmount].
  ///
  /// Returns a non-negative [Money] for tips and a non-positive [Money]
  /// for discounts.
  Money resolve(Money baseAmount);
}

/// Percentage-based tip or discount expressed in integer [basisPoints].
///
/// `100` bps = `1 %`, `1000` bps = `10 %`, `1250` bps = `12.5 %`.
final class PercentageAdjustment extends BillAdjustment {
  /// Creates a [PercentageAdjustment] with raw [basisPoints].
  const PercentageAdjustment({
    required super.kind,
    required this.basisPoints,
  });

  /// Creates a tip expressed in [basisPoints] (`100` = `1 %`).
  const PercentageAdjustment.tip({required this.basisPoints})
      : super(kind: AdjustmentKind.tip);

  /// Creates a discount expressed in [basisPoints] (`100` = `1 %`).
  const PercentageAdjustment.discount({required this.basisPoints})
      : super(kind: AdjustmentKind.discount);

  /// Convenience constructor for whole-percentage tips (e.g. `10` -> `10 %`).
  const PercentageAdjustment.tipPercent(int percent)
      : basisPoints = percent * 100,
        super(kind: AdjustmentKind.tip);

  /// Convenience constructor for whole-percentage discounts
  /// (e.g. `15` -> `15 %`).
  const PercentageAdjustment.discountPercent(int percent)
      : basisPoints = percent * 100,
        super(kind: AdjustmentKind.discount);

  /// Non-negative percentage magnitude in basis points (`100` bps = `1 %`).
  final int basisPoints;

  @override
  Money resolve(Money baseAmount) {
    final magnitude = baseAmount.percentageByBasisPoints(basisPoints);
    return switch (kind) {
      AdjustmentKind.tip => magnitude,
      AdjustmentKind.discount => -magnitude,
    };
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is PercentageAdjustment &&
        other.kind == kind &&
        other.basisPoints == basisPoints;
  }

  @override
  int get hashCode => Object.hash(PercentageAdjustment, kind, basisPoints);

  @override
  String toString() =>
      'PercentageAdjustment(kind: ${kind.name}, basisPoints: $basisPoints)';
}

/// Fixed-amount tip or discount expressed as a non-negative [Money] magnitude.
final class FixedAmountAdjustment extends BillAdjustment {
  /// Creates a [FixedAmountAdjustment] with non-negative [amount].
  const FixedAmountAdjustment({
    required super.kind,
    required this.amount,
  });

  /// Creates a fixed-amount tip.
  const FixedAmountAdjustment.tip({required this.amount})
      : super(kind: AdjustmentKind.tip);

  /// Creates a fixed-amount discount.
  const FixedAmountAdjustment.discount({required this.amount})
      : super(kind: AdjustmentKind.discount);

  /// Non-negative monetary magnitude of this adjustment.
  final Money amount;

  @override
  Money resolve(Money baseAmount) {
    if (!baseAmount.hasSameCurrency(amount)) {
      throw ArgumentError(
        'Currency mismatch between base (${baseAmount.currencyCode}) and '
        'adjustment (${amount.currencyCode}).',
      );
    }
    return switch (kind) {
      AdjustmentKind.tip => amount,
      AdjustmentKind.discount => -amount,
    };
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is FixedAmountAdjustment &&
        other.kind == kind &&
        other.amount == amount;
  }

  @override
  int get hashCode => Object.hash(FixedAmountAdjustment, kind, amount);

  @override
  String toString() =>
      'FixedAmountAdjustment(kind: ${kind.name}, amount: $amount)';
}
