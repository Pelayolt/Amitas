import 'package:amitas/core/error/failure.dart';
import 'package:amitas/core/money/money.dart';
import 'package:amitas/core/result/result.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill_item.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill_split_summary.dart';
import 'package:amitas/features/bill_splitter/domain/strategies/bill_validation.dart';
import 'package:amitas/features/bill_splitter/domain/strategies/split_strategy.dart';

/// Splits a [Bill] according to individual and shared item claims, plus
/// proportional discount and tip allocation.
///
/// Key properties:
/// - 100 % integer-cent arithmetic (`Money`), zero `double`.
/// - Supports both shared center dishes (`ItemAllocationMode.shared`) and
///   unit-based grouped lines (`ItemAllocationMode.perUnit`, e.g. `4x Caña`).
/// - Tracks cumulative rounding bias across participants so no single diner
///   systematically absorbs extra remainder cents across repeated shared items.
/// - Allocates proportional tip/discount across both assigned diners and any
///   unassigned balance so totals always reconcile to the exact cent.
final class ByItemSplitStrategy implements SplitStrategy {
  /// Creates a [ByItemSplitStrategy].
  const ByItemSplitStrategy();

  static const int _unassignedBucketTieRank = 1 << 30;

  @override
  String get id => 'by_item';

  @override
  Result<BillSplitSummary, Failure> calculate(Bill bill) {
    final validation = validateBillForSplit(
      bill,
      enforcePerUnitLimits: true,
    );
    if (validation.failure != null) {
      return Err(validation.failure!);
    }

    final totals = validation.totals!;
    final currency = bill.currencyCode;
    final zero = Money.zero(currencyCode: currency);

    final participantIds = [
      for (final participant in bill.participants) participant.id,
    ];
    final participantOrder = <String, int>{
      for (var i = 0; i < participantIds.length; i++) participantIds[i]: i,
    };

    // Cumulative net rounding cents received per participant to break equal
    // remainder ties fairly across multiple shared items and adjustments.
    final roundingBias = <String, int>{
      for (final id in participantIds) id: 0,
    };
    final subtotalCentsByParticipant = <String, int>{
      for (final id in participantIds) id: 0,
    };
    final allocationsByParticipant = <String, List<ParticipantItemAllocation>>{
      for (final id in participantIds) id: <ParticipantItemAllocation>[],
    };

    var unassignedItemsSubtotalCents = 0;
    var unassignedItemsCount = 0;
    final itemDetails = <ItemSplitDetail>[];

    for (final item in bill.items) {
      final itemClaims = bill.claimsForItem(item.id).toList()
        ..sort(
          (a, b) => participantOrder[a.participantId]!
              .compareTo(participantOrder[b.participantId]!),
        );

      if (itemClaims.isEmpty) {
        final unassignedAmount = item.totalPrice;
        unassignedItemsSubtotalCents += unassignedAmount.cents;
        if (unassignedAmount.isPositive) {
          unassignedItemsCount += 1;
        }
        itemDetails.add(
          ItemSplitDetail(
            item: item,
            amountByParticipantId: const {},
            unassignedAmount: unassignedAmount,
            claimedShares: 0,
            remainingUnits: item.allocationMode == ItemAllocationMode.perUnit
                ? item.quantity
                : 1,
          ),
        );
        continue;
      }

      var claimedShares = 0;
      for (final claim in itemClaims) {
        claimedShares += claim.shares;
      }

      final isPerUnit =
          item.allocationMode == ItemAllocationMode.perUnit &&
          item.quantity > 1;
      final remainingUnits = isPerUnit ? item.quantity - claimedShares : 0;
      final denominator = isPerUnit ? item.quantity : claimedShares;

      final weights = <int>[
        for (final claim in itemClaims) claim.shares,
        if (remainingUnits > 0) remainingUnits,
      ];
      final tieRanks = <int>[
        for (final claim in itemClaims) roundingBias[claim.participantId]!,
        if (remainingUnits > 0) _unassignedBucketTieRank,
      ];

      final parts = item.totalPrice.splitByWeights(
        weights,
        tieBreakerRanks: tieRanks,
      );

      final amountByParticipant = <String, Money>{};
      final totalWeight = BigInt.from(denominator);
      final absItemCents = BigInt.from(item.totalPrice.cents.abs());

      for (var i = 0; i < itemClaims.length; i++) {
        final claim = itemClaims[i];
        final allocated = parts[i];
        amountByParticipant[claim.participantId] = allocated;
        subtotalCentsByParticipant[claim.participantId] =
            subtotalCentsByParticipant[claim.participantId]! + allocated.cents;
        allocationsByParticipant[claim.participantId]!.add(
          ParticipantItemAllocation(
            itemId: item.id,
            itemName: item.name,
            shares: claim.shares,
            totalItemShares: denominator,
            amount: allocated,
          ),
        );

        final baseShare =
            ((absItemCents * BigInt.from(claim.shares)) ~/ totalWeight).toInt();
        if (allocated.cents.abs() > baseShare) {
          roundingBias[claim.participantId] =
              roundingBias[claim.participantId]! + allocated.cents.sign;
        }
      }

      final unassignedAmount = remainingUnits > 0 ? parts.last : zero;
      unassignedItemsSubtotalCents += unassignedAmount.cents;
      if (unassignedAmount.isPositive) {
        unassignedItemsCount += 1;
      }

      itemDetails.add(
        ItemSplitDetail(
          item: item,
          amountByParticipantId: amountByParticipant,
          unassignedAmount: unassignedAmount,
          claimedShares: claimedShares,
          remainingUnits: remainingUnits,
        ),
      );
    }

    final unassignedItemsSubtotal = Money.fromCents(
      unassignedItemsSubtotalCents,
      currencyCode: currency,
    );

    final discountDistribution = _distributeAdjustment(
      adjustmentTotal: totals.discountTotal,
      participantIds: participantIds,
      subtotalCentsByParticipant: subtotalCentsByParticipant,
      unassignedSubtotalCents: unassignedItemsSubtotalCents,
      roundingBias: roundingBias,
      currencyCode: currency,
    );

    final tipDistribution = _distributeAdjustment(
      adjustmentTotal: totals.tipTotal,
      participantIds: participantIds,
      subtotalCentsByParticipant: subtotalCentsByParticipant,
      unassignedSubtotalCents: unassignedItemsSubtotalCents,
      roundingBias: roundingBias,
      currencyCode: currency,
    );

    var assignedTotalCents = 0;
    final participantShares = <ParticipantShare>[];

    for (final participant in bill.participants) {
      final pId = participant.id;
      final pItemsSubtotal = Money.fromCents(
        subtotalCentsByParticipant[pId]!,
        currencyCode: currency,
      );
      final pDiscount = discountDistribution.byParticipant[pId]!;
      final pTip = tipDistribution.byParticipant[pId]!;
      final pTotal = pItemsSubtotal + pDiscount + pTip;
      assignedTotalCents += pTotal.cents;

      participantShares.add(
        ParticipantShare(
          participant: participant,
          allocations: allocationsByParticipant[pId]!,
          itemsSubtotal: pItemsSubtotal,
          discountShare: pDiscount,
          tipShare: pTip,
          total: pTotal,
        ),
      );
    }

    final unassignedDiscount = discountDistribution.unassignedShare;
    final unassignedTip = tipDistribution.unassignedShare;
    final unassignedTotal =
        unassignedItemsSubtotal + unassignedDiscount + unassignedTip;

    return Success(
      BillSplitSummary(
        billId: bill.id,
        currencyCode: currency,
        strategyId: id,
        itemsSubtotal: totals.itemsSubtotal,
        discountTotal: totals.discountTotal,
        tipTotal: totals.tipTotal,
        grandTotal: totals.grandTotal,
        assignedTotal: Money.fromCents(
          assignedTotalCents,
          currencyCode: currency,
        ),
        unassignedItemsSubtotal: unassignedItemsSubtotal,
        unassignedDiscountShare: unassignedDiscount,
        unassignedTipShare: unassignedTip,
        unassignedTotal: unassignedTotal,
        unassignedItemsCount: unassignedItemsCount,
        participantShares: participantShares,
        itemDetails: itemDetails,
      ),
    );
  }

  ({Map<String, Money> byParticipant, Money unassignedShare})
      _distributeAdjustment({
    required Money adjustmentTotal,
    required List<String> participantIds,
    required Map<String, int> subtotalCentsByParticipant,
    required int unassignedSubtotalCents,
    required Map<String, int> roundingBias,
    required String currencyCode,
  }) {
    final zero = Money.zero(currencyCode: currencyCode);
    final byParticipant = <String, Money>{
      for (final id in participantIds) id: zero,
    };

    if (adjustmentTotal.isZero) {
      return (byParticipant: byParticipant, unassignedShare: zero);
    }

    final weights = <int>[
      for (final id in participantIds) subtotalCentsByParticipant[id]!,
      unassignedSubtotalCents,
    ];
    final totalWeight = weights.fold<int>(0, (sum, w) => sum + w);

    // Edge case: bill has 0,00 € items subtotal (e.g. empty or free items)
    // but a fixed-amount tip was explicitly set.
    if (totalWeight == 0) {
      if (participantIds.isEmpty) {
        return (byParticipant: byParticipant, unassignedShare: adjustmentTotal);
      }
      final equalWeights = List<int>.filled(participantIds.length, 1);
      final sign = adjustmentTotal.cents.sign;
      final tieRanks = [
        for (final id in participantIds) sign * roundingBias[id]!,
      ];
      final parts = adjustmentTotal.splitByWeights(
        equalWeights,
        tieBreakerRanks: tieRanks,
      );
      final absBase = adjustmentTotal.cents.abs() ~/ participantIds.length;
      for (var i = 0; i < participantIds.length; i++) {
        final id = participantIds[i];
        byParticipant[id] = parts[i];
        if (parts[i].cents.abs() > absBase) {
          roundingBias[id] = roundingBias[id]! + sign;
        }
      }
      return (byParticipant: byParticipant, unassignedShare: zero);
    }

    final sign = adjustmentTotal.cents.sign;
    // For positive adjustments (tips), favor participants with lowest prior
    // overpay; for negative adjustments (discounts), favor participants with
    // highest prior overpay so rounding balances out.
    final tieRanks = <int>[
      for (final id in participantIds) sign * roundingBias[id]!,
      _unassignedBucketTieRank,
    ];

    final parts = adjustmentTotal.splitByWeights(
      weights,
      tieBreakerRanks: tieRanks,
    );
    final totalWeightBig = BigInt.from(totalWeight);
    final absAdjustmentBig = BigInt.from(adjustmentTotal.cents.abs());

    for (var i = 0; i < participantIds.length; i++) {
      final id = participantIds[i];
      final share = parts[i];
      byParticipant[id] = share;
      if (weights[i] > 0) {
        final baseShare =
            ((absAdjustmentBig * BigInt.from(weights[i])) ~/ totalWeightBig)
                .toInt();
        if (share.cents.abs() > baseShare) {
          roundingBias[id] = roundingBias[id]! + sign;
        }
      }
    }

    return (byParticipant: byParticipant, unassignedShare: parts.last);
  }
}
