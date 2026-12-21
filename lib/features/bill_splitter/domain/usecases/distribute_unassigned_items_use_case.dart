import 'package:amitas/core/error/failure.dart';
import 'package:amitas/core/result/result.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill_item.dart';
import 'package:amitas/features/bill_splitter/domain/entities/item_claim.dart';

/// Host superpower that distributes all unassigned (or partially unassigned)
/// items evenly across every participant on the table in one action.
///
/// - Completely unclaimed items become `shared` with `shares = 1` per diner.
/// - Partially claimed `perUnit` items preserve every diner's already-claimed
///   units and split only the orphan remaining units equally across the table,
///   simplifying the resulting integer weights by their GCD.
final class DistributeUnassignedItemsUseCase {
  /// Creates a [DistributeUnassignedItemsUseCase].
  const DistributeUnassignedItemsUseCase();

  /// Returns an updated [Bill] where every item is fully assigned, or an [Err]
  /// if the bill is locked or has no participants.
  Result<Bill, Failure> call(Bill bill) {
    if (bill.isLocked) {
      return const Err(DomainFailure.billLocked());
    }

    if (bill.participants.isEmpty) {
      return const Err(
        DomainFailure(
          message: 'Añade al menos un comensal antes de repartir artículos '
              'sin asignar.',
          code: 'no_participants',
        ),
      );
    }

    final participantCount = bill.participants.length;
    final updatedItems = <BillItem>[];
    final updatedClaims = <ItemClaim>[];

    for (final item in bill.items) {
      final itemClaims = bill.claimsForItem(item.id);

      if (itemClaims.isEmpty) {
        updatedItems.add(
          item.allocationMode == ItemAllocationMode.shared
              ? item
              : item.copyWith(allocationMode: ItemAllocationMode.shared),
        );
        for (final participant in bill.participants) {
          updatedClaims.add(
            ItemClaim(
              itemId: item.id,
              participantId: participant.id,
            ),
          );
        }
        continue;
      }

      final isPerUnit =
          item.allocationMode == ItemAllocationMode.perUnit &&
          item.quantity > 1;
      if (!isPerUnit) {
        updatedItems.add(item);
        updatedClaims.addAll(itemClaims);
        continue;
      }

      var claimedUnits = 0;
      for (final claim in itemClaims) {
        claimedUnits += claim.shares;
      }
      final remainingUnits = item.quantity - claimedUnits;

      if (remainingUnits <= 0) {
        updatedItems.add(item);
        updatedClaims.addAll(itemClaims);
        continue;
      }

      // Preserve exact prior claims while splitting only remainingUnits equally
      // among all diners: newWeight[p] = existing[p] * N + remainingUnits.
      final rawSharesByParticipant = <String, int>{};
      var overallGcd = 0;

      for (final participant in bill.participants) {
        final existing = bill.sharesFor(
          itemId: item.id,
          participantId: participant.id,
        );
        final rawShare = (existing * participantCount) + remainingUnits;
        rawSharesByParticipant[participant.id] = rawShare;
        overallGcd = _gcd(overallGcd, rawShare);
      }

      final divisor = overallGcd == 0 ? 1 : overallGcd;
      updatedItems.add(
        item.copyWith(allocationMode: ItemAllocationMode.shared),
      );
      for (final participant in bill.participants) {
        final simplified = rawSharesByParticipant[participant.id]! ~/ divisor;
        updatedClaims.add(
          ItemClaim(
            itemId: item.id,
            participantId: participant.id,
            shares: simplified,
          ),
        );
      }
    }

    return Success(
      bill.copyWith(
        items: updatedItems,
        claims: updatedClaims,
      ),
    );
  }

  static int _gcd(int a, int b) {
    var x = a.abs();
    var y = b.abs();
    while (y != 0) {
      final remainder = x % y;
      x = y;
      y = remainder;
    }
    return x;
  }
}
