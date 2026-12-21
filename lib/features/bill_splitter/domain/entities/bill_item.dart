import 'package:amitas/core/money/money.dart';
import 'package:meta/meta.dart';

/// Determines how claims on a [BillItem] are interpreted during splitting.
enum ItemAllocationMode {
  /// The entire [BillItem.totalPrice] is divided proportionally among all
  /// active claims according to their share weights (ideal for center dishes).
  shared,

  /// Claims represent discrete units out of [BillItem.quantity] (ideal for
  /// grouped receipt lines such as `4x Caña - 10,00 €`). Unclaimed units
  /// remain in the unassigned pool until claimed.
  perUnit,
}

/// Represents a single line item extracted from a receipt or entered manually.
///
/// Stores [totalPrice] as the authoritative integer-cent line total to avoid
/// rounding mismatches on bundle pricing (e.g. `3x = 10,00 €`).
@immutable
final class BillItem {
  /// Creates an immutable [BillItem].
  ///
  /// Defaults [allocationMode] to [ItemAllocationMode.perUnit] when
  /// [quantity] is greater than 1, and [ItemAllocationMode.shared] otherwise.
  const BillItem({
    required this.id,
    required this.name,
    required this.totalPrice,
    this.quantity = 1,
    ItemAllocationMode? allocationMode,
  }) : allocationMode = allocationMode ??
            (quantity > 1
                ? ItemAllocationMode.perUnit
                : ItemAllocationMode.shared);

  /// Creates a [BillItem] from a single [unitPrice] multiplied by [quantity].
  factory BillItem.fromUnitPrice({
    required String id,
    required String name,
    required Money unitPrice,
    int quantity = 1,
    ItemAllocationMode? allocationMode,
  }) {
    return BillItem(
      id: id,
      name: name,
      totalPrice: unitPrice * quantity,
      quantity: quantity,
      allocationMode: allocationMode,
    );
  }

  /// Stable identifier for this line item (e.g. `i_1`).
  final String id;

  /// Human-readable item description.
  final String name;

  /// Authoritative line total in exact cents.
  final Money totalPrice;

  /// Number of units represented by this line (must be >= 1).
  final int quantity;

  /// How claims are distributed across this line item.
  final ItemAllocationMode allocationMode;

  /// Approximate floor unit price for display hints only.
  ///
  /// Never use this value for financial summation; always use [totalPrice].
  Money get approximateUnitPrice {
    if (quantity <= 1) return totalPrice;
    return Money.fromCents(
      totalPrice.cents ~/ quantity,
      currencyCode: totalPrice.currencyCode,
    );
  }

  /// Returns a copy of this item with the provided fields updated.
  BillItem copyWith({
    String? id,
    String? name,
    Money? totalPrice,
    int? quantity,
    ItemAllocationMode? allocationMode,
  }) {
    return BillItem(
      id: id ?? this.id,
      name: name ?? this.name,
      totalPrice: totalPrice ?? this.totalPrice,
      quantity: quantity ?? this.quantity,
      allocationMode: allocationMode ?? this.allocationMode,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is BillItem &&
        other.id == id &&
        other.name == name &&
        other.totalPrice == totalPrice &&
        other.quantity == quantity &&
        other.allocationMode == allocationMode;
  }

  @override
  int get hashCode =>
      Object.hash(id, name, totalPrice, quantity, allocationMode);

  @override
  String toString() =>
      'BillItem(id: $id, name: $name, qty: $quantity, '
      'totalPrice: $totalPrice, mode: ${allocationMode.name})';
}
