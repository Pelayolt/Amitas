import 'package:amitas/core/money/money.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill_item.dart';
import 'package:amitas/features/bill_splitter/domain/entities/participant.dart';
import 'package:meta/meta.dart';

/// Breakdown of a single [BillItem] portion allocated to a participant.
@immutable
final class ParticipantItemAllocation {
  /// Creates a [ParticipantItemAllocation].
  const ParticipantItemAllocation({
    required this.itemId,
    required this.itemName,
    required this.shares,
    required this.totalItemShares,
    required this.amount,
  });

  /// Identifier of the allocated [BillItem].
  final String itemId;

  /// Name of the allocated [BillItem].
  final String itemName;

  /// Number of shares held by this participant on the item.
  final int shares;

  /// Denominator representing total shares (or units) on the item.
  final int totalItemShares;

  /// Exact monetary share in cents allocated to this participant.
  final Money amount;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is ParticipantItemAllocation &&
        other.itemId == itemId &&
        other.itemName == itemName &&
        other.shares == shares &&
        other.totalItemShares == totalItemShares &&
        other.amount == amount;
  }

  @override
  int get hashCode =>
      Object.hash(itemId, itemName, shares, totalItemShares, amount);

  @override
  String toString() =>
      'ParticipantItemAllocation(itemId: $itemId, $shares/$totalItemShares, '
      'amount: $amount)';
}

/// Complete financial summary for a single [Participant].
@immutable
final class ParticipantShare {
  /// Creates an immutable [ParticipantShare].
  ParticipantShare({
    required this.participant,
    required List<ParticipantItemAllocation> allocations,
    required this.itemsSubtotal,
    required this.discountShare,
    required this.tipShare,
    required this.total,
  }) : allocations = List<ParticipantItemAllocation>.unmodifiable(allocations);

  /// The diner this summary belongs to.
  final Participant participant;

  /// Itemized portions allocated to this diner.
  final List<ParticipantItemAllocation> allocations;

  /// Exact sum of all [allocations] before bill adjustments.
  final Money itemsSubtotal;

  /// Proportional share of the bill discount (non-positive).
  final Money discountShare;

  /// Proportional share of the bill tip (non-negative).
  final Money tipShare;

  /// Final exact amount owed: `itemsSubtotal + discountShare + tipShare`.
  final Money total;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is ParticipantShare &&
        other.participant == participant &&
        _listEquals(other.allocations, allocations) &&
        other.itemsSubtotal == itemsSubtotal &&
        other.discountShare == discountShare &&
        other.tipShare == tipShare &&
        other.total == total;
  }

  @override
  int get hashCode => Object.hash(
        participant,
        Object.hashAll(allocations),
        itemsSubtotal,
        discountShare,
        tipShare,
        total,
      );

  @override
  String toString() =>
      'ParticipantShare(${participant.id}: items=$itemsSubtotal, '
      'discount=$discountShare, tip=$tipShare, total=$total)';

  static bool _listEquals<E>(List<E> a, List<E> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

/// Per-item allocation details showing how much of an item is assigned and
/// how much remains unassigned.
@immutable
final class ItemSplitDetail {
  /// Creates an immutable [ItemSplitDetail].
  ItemSplitDetail({
    required this.item,
    required Map<String, Money> amountByParticipantId,
    required this.unassignedAmount,
    required this.claimedShares,
    required this.remainingUnits,
  }) : amountByParticipantId =
            Map<String, Money>.unmodifiable(amountByParticipantId);

  /// The source receipt line item.
  final BillItem item;

  /// Exact monetary share allocated per participant ID.
  final Map<String, Money> amountByParticipantId;

  /// Remaining monetary amount not yet assigned to any participant.
  final Money unassignedAmount;

  /// Total claimed shares across all participants on this item.
  final int claimedShares;

  /// Remaining unclaimed units (`0` once fully assigned).
  final int remainingUnits;

  /// Whether this item has zero unassigned monetary balance.
  bool get isFullyAssigned => unassignedAmount.isZero;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is ItemSplitDetail &&
        other.item == item &&
        _mapEquals(other.amountByParticipantId, amountByParticipantId) &&
        other.unassignedAmount == unassignedAmount &&
        other.claimedShares == claimedShares &&
        other.remainingUnits == remainingUnits;
  }

  @override
  int get hashCode => Object.hash(
        item,
        Object.hashAllUnordered(amountByParticipantId.entries),
        unassignedAmount,
        claimedShares,
        remainingUnits,
      );

  @override
  String toString() =>
      'ItemSplitDetail(${item.id}: unassigned=$unassignedAmount, '
      'claimedShares=$claimedShares, remainingUnits=$remainingUnits)';

  static bool _mapEquals<K, V>(Map<K, V> a, Map<K, V> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (final entry in a.entries) {
      if (!b.containsKey(entry.key) || b[entry.key] != entry.value) {
        return false;
      }
    }
    return true;
  }
}

/// Complete penny-exact split result for a `Bill`.
///
/// Guarantees strict accounting invariants:
/// - `grandTotal == itemsSubtotal + discountTotal + tipTotal`
/// - `assignedTotal + unassignedTotal == grandTotal`
/// - `sum(participantShares.total) == assignedTotal`
@immutable
final class BillSplitSummary {
  /// Creates an immutable [BillSplitSummary].
  BillSplitSummary({
    required this.billId,
    required this.currencyCode,
    required this.strategyId,
    required this.itemsSubtotal,
    required this.discountTotal,
    required this.tipTotal,
    required this.grandTotal,
    required this.assignedTotal,
    required this.unassignedItemsSubtotal,
    required this.unassignedDiscountShare,
    required this.unassignedTipShare,
    required this.unassignedTotal,
    required this.unassignedItemsCount,
    required List<ParticipantShare> participantShares,
    required List<ItemSplitDetail> itemDetails,
  })  : participantShares =
            List<ParticipantShare>.unmodifiable(participantShares),
        itemDetails = List<ItemSplitDetail>.unmodifiable(itemDetails);

  /// Identifier of the source bill.
  final String billId;

  /// Currency code of all monetary values in this summary.
  final String currencyCode;

  /// Identifier of the strategy that produced this summary.
  final String strategyId;

  /// Sum of all item totals before discount and tip.
  final Money itemsSubtotal;

  /// Total bill discount (non-positive).
  final Money discountTotal;

  /// Total bill tip (non-negative).
  final Money tipTotal;

  /// Final total bill amount: `itemsSubtotal + discountTotal + tipTotal`.
  final Money grandTotal;

  /// Sum of final totals assigned to participants.
  final Money assignedTotal;

  /// Sum of item amounts not yet assigned to any participant.
  final Money unassignedItemsSubtotal;

  /// Portion of [discountTotal] corresponding to unassigned items.
  final Money unassignedDiscountShare;

  /// Portion of [tipTotal] corresponding to unassigned items.
  final Money unassignedTipShare;

  /// Total remaining amount to assign (items + proportional adjustments).
  final Money unassignedTotal;

  /// Number of bill items that still have a positive unassigned balance.
  final int unassignedItemsCount;

  /// Exact per-participant breakdowns ordered by `Bill.participants`.
  final List<ParticipantShare> participantShares;

  /// Exact per-item breakdowns ordered by `Bill.items`.
  final List<ItemSplitDetail> itemDetails;

  /// Whether 100 % of the bill balance has been assigned (`0,00 €` remaining).
  bool get isFullyAssigned =>
      unassignedTotal.isZero && unassignedItemsCount == 0;

  /// Looks up the [ParticipantShare] for [participantId], or `null` if absent.
  ParticipantShare? shareForParticipant(String participantId) {
    for (final share in participantShares) {
      if (share.participant.id == participantId) return share;
    }
    return null;
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is BillSplitSummary &&
        other.billId == billId &&
        other.currencyCode == currencyCode &&
        other.strategyId == strategyId &&
        other.itemsSubtotal == itemsSubtotal &&
        other.discountTotal == discountTotal &&
        other.tipTotal == tipTotal &&
        other.grandTotal == grandTotal &&
        other.assignedTotal == assignedTotal &&
        other.unassignedItemsSubtotal == unassignedItemsSubtotal &&
        other.unassignedDiscountShare == unassignedDiscountShare &&
        other.unassignedTipShare == unassignedTipShare &&
        other.unassignedTotal == unassignedTotal &&
        other.unassignedItemsCount == unassignedItemsCount &&
        _listEquals(other.participantShares, participantShares) &&
        _listEquals(other.itemDetails, itemDetails);
  }

  @override
  int get hashCode => Object.hash(
        billId,
        currencyCode,
        strategyId,
        itemsSubtotal,
        discountTotal,
        tipTotal,
        grandTotal,
        assignedTotal,
        unassignedItemsSubtotal,
        unassignedDiscountShare,
        unassignedTipShare,
        unassignedTotal,
        unassignedItemsCount,
        Object.hashAll(participantShares),
        Object.hashAll(itemDetails),
      );

  @override
  String toString() =>
      'BillSplitSummary(billId: $billId, grandTotal: $grandTotal, '
      'assigned: $assignedTotal, unassigned: $unassignedTotal, '
      'unassignedItemsCount: $unassignedItemsCount)';

  static bool _listEquals<E>(List<E> a, List<E> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}
