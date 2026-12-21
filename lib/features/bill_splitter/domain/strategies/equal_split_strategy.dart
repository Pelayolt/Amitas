import 'package:amitas/core/error/failure.dart';
import 'package:amitas/core/money/money.dart';
import 'package:amitas/core/result/result.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill_split_summary.dart';
import 'package:amitas/features/bill_splitter/domain/strategies/bill_validation.dart';
import 'package:amitas/features/bill_splitter/domain/strategies/split_strategy.dart';

/// Splits the entire [Bill] evenly across all participants to the exact cent.
///
/// Uses a cumulative rounding-bias tracker across items, discount, and tip so
/// that:
/// - Every individual item sums exactly to its `totalPrice`.
/// - Every participant's final total differs by at most 1 cent from any other
///   participant.
/// - Grand total reconciles to the exact cent with zero floating-point drift.
final class EqualSplitStrategy implements SplitStrategy {
  /// Creates an [EqualSplitStrategy].
  const EqualSplitStrategy();

  @override
  String get id => 'equal';

  @override
  Result<BillSplitSummary, Failure> calculate(Bill bill) {
    final validation = validateBillForSplit(
      bill,
      enforcePerUnitLimits: false,
    );
    if (validation.failure != null) {
      return Err(validation.failure!);
    }

    final totals = validation.totals!;
    final currency = bill.currencyCode;
    final zero = Money.zero(currencyCode: currency);

    // If no participants have been added yet, report 100 % as unassigned
    // without failing so the UI can switch strategies seamlessly at any point.
    if (bill.participants.isEmpty) {
      var unassignedItemsCount = 0;
      final itemDetails = <ItemSplitDetail>[];
      for (final item in bill.items) {
        if (item.totalPrice.isPositive) {
          unassignedItemsCount += 1;
        }
        itemDetails.add(
          ItemSplitDetail(
            item: item,
            amountByParticipantId: const {},
            unassignedAmount: item.totalPrice,
            claimedShares: 0,
            remainingUnits: item.quantity,
          ),
        );
      }

      return Success(
        BillSplitSummary(
          billId: bill.id,
          currencyCode: currency,
          strategyId: id,
          itemsSubtotal: totals.itemsSubtotal,
          discountTotal: totals.discountTotal,
          tipTotal: totals.tipTotal,
          grandTotal: totals.grandTotal,
          assignedTotal: zero,
          unassignedItemsSubtotal: totals.itemsSubtotal,
          unassignedDiscountShare: totals.discountTotal,
          unassignedTipShare: totals.tipTotal,
          unassignedTotal: totals.grandTotal,
          unassignedItemsCount: unassignedItemsCount,
          participantShares: const [],
          itemDetails: itemDetails,
        ),
      );
    }

    final participantCount = bill.participants.length;
    final equalWeights = List<int>.filled(participantCount, 1);
    final roundingBias = List<int>.filled(participantCount, 0);
    final subtotalCents = List<int>.filled(participantCount, 0);
    final allocationsByIndex = List<List<ParticipantItemAllocation>>.generate(
      participantCount,
      (_) => <ParticipantItemAllocation>[],
    );
    final itemDetails = <ItemSplitDetail>[];

    for (final item in bill.items) {
      final parts = _splitEquallyWithBias(
        amount: item.totalPrice,
        equalWeights: equalWeights,
        roundingBias: roundingBias,
      );

      final amountByParticipant = <String, Money>{};
      for (var i = 0; i < participantCount; i++) {
        final participant = bill.participants[i];
        final share = parts[i];
        amountByParticipant[participant.id] = share;
        subtotalCents[i] += share.cents;
        allocationsByIndex[i].add(
          ParticipantItemAllocation(
            itemId: item.id,
            itemName: item.name,
            shares: 1,
            totalItemShares: participantCount,
            amount: share,
          ),
        );
      }

      itemDetails.add(
        ItemSplitDetail(
          item: item,
          amountByParticipantId: amountByParticipant,
          unassignedAmount: zero,
          claimedShares: participantCount,
          remainingUnits: 0,
        ),
      );
    }

    final discountParts = _splitEquallyWithBias(
      amount: totals.discountTotal,
      equalWeights: equalWeights,
      roundingBias: roundingBias,
    );
    final tipParts = _splitEquallyWithBias(
      amount: totals.tipTotal,
      equalWeights: equalWeights,
      roundingBias: roundingBias,
    );

    final participantShares = <ParticipantShare>[];
    var assignedTotalCents = 0;

    for (var i = 0; i < participantCount; i++) {
      final participant = bill.participants[i];
      final pItemsSubtotal = Money.fromCents(
        subtotalCents[i],
        currencyCode: currency,
      );
      final pDiscount = discountParts[i];
      final pTip = tipParts[i];
      final pTotal = pItemsSubtotal + pDiscount + pTip;
      assignedTotalCents += pTotal.cents;

      participantShares.add(
        ParticipantShare(
          participant: participant,
          allocations: allocationsByIndex[i],
          itemsSubtotal: pItemsSubtotal,
          discountShare: pDiscount,
          tipShare: pTip,
          total: pTotal,
        ),
      );
    }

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
        unassignedItemsSubtotal: zero,
        unassignedDiscountShare: zero,
        unassignedTipShare: zero,
        unassignedTotal: zero,
        unassignedItemsCount: 0,
        participantShares: participantShares,
        itemDetails: itemDetails,
      ),
    );
  }

  List<Money> _splitEquallyWithBias({
    required Money amount,
    required List<int> equalWeights,
    required List<int> roundingBias,
  }) {
    if (amount.isZero) {
      return List<Money>.filled(
        equalWeights.length,
        Money.zero(currencyCode: amount.currencyCode),
      );
    }

    final sign = amount.cents.sign;
    final tieRanks = [
      for (final bias in roundingBias) sign * bias,
    ];
    final parts = amount.splitByWeights(
      equalWeights,
      tieBreakerRanks: tieRanks,
    );
    final absBase = amount.cents.abs() ~/ equalWeights.length;

    for (var i = 0; i < parts.length; i++) {
      if (parts[i].cents.abs() > absBase) {
        roundingBias[i] += sign;
      }
    }

    return parts;
  }
}
