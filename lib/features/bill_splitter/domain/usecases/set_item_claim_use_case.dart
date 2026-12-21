import 'package:amitas/core/error/failure.dart';
import 'package:amitas/core/result/result.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill_item.dart';
import 'package:amitas/features/bill_splitter/domain/entities/item_claim.dart';

/// Strictly declarative and idempotent use case corresponding to the
/// `SET_CLAIM` domain action.
///
/// Replaying the same invocation multiple times (e.g. after a P2P reconnect
/// draining `pendingActions`) always converges to the exact same [Bill] state.
final class SetItemClaimUseCase {
  /// Creates a [SetItemClaimUseCase].
  const SetItemClaimUseCase();

  /// Applies the desired claim state for ([itemId], [participantId]) on [bill].
  ///
  /// - When [selected] is `false` (or [shares] is `0`), removes any claim for
  ///   that pair.
  /// - When [selected] is `true`, sets the participant's claim to exactly
  ///   [shares] (`>= 1`), validating capacity for `perUnit` items.
  /// - Fails with [DomainFailure.billLocked] if `bill.isLocked` is `true`.
  Result<Bill, Failure> call({
    required Bill bill,
    required String itemId,
    required String participantId,
    required bool selected,
    int shares = 1,
  }) {
    if (bill.isLocked) {
      return const Err(DomainFailure.billLocked());
    }

    final item = bill.findItemById(itemId);
    if (item == null) {
      return Err(
        ValidationFailure(
          message: 'Artículo no encontrado: $itemId.',
          code: 'item_not_found',
        ),
      );
    }

    if (bill.findParticipantById(participantId) == null) {
      return Err(
        ValidationFailure(
          message: 'Comensal no encontrado: $participantId.',
          code: 'participant_not_found',
        ),
      );
    }

    if (shares < 0) {
      return const Err(
        ValidationFailure(
          message: 'El número de participaciones no puede ser negativo.',
          code: 'negative_shares',
        ),
      );
    }

    final remainingClaims = bill.claims
        .where(
          (claim) =>
              !(claim.itemId == itemId && claim.participantId == participantId),
        )
        .toList();

    if (!selected || shares == 0) {
      return Success(bill.copyWith(claims: remainingClaims));
    }

    if (item.allocationMode == ItemAllocationMode.perUnit &&
        item.quantity > 1) {
      var otherClaimedUnits = 0;
      for (final claim in remainingClaims) {
        if (claim.itemId == itemId) {
          otherClaimedUnits += claim.shares;
        }
      }
      if (otherClaimedUnits + shares > item.quantity) {
        return Err(
          ValidationFailure(
            message: 'No hay suficientes unidades disponibles en '
                '"${item.name}" (disponibles: '
                '${item.quantity - otherClaimedUnits}).',
            code: 'exceeds_item_quantity',
          ),
        );
      }
    }

    final updatedClaims = [
      ...remainingClaims,
      ItemClaim(
        itemId: itemId,
        participantId: participantId,
        shares: shares,
      ),
    ];

    return Success(bill.copyWith(claims: updatedClaims));
  }
}
