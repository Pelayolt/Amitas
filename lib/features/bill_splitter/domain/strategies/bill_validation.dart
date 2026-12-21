import 'package:amitas/core/error/failure.dart';
import 'package:amitas/core/money/money.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill_adjustment.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill_item.dart';

/// Resolved and validated bill-level monetary totals shared across strategies.
final class ValidatedBillTotals {
  /// Creates [ValidatedBillTotals].
  const ValidatedBillTotals({
    required this.itemsSubtotal,
    required this.discountTotal,
    required this.tipTotal,
    required this.grandTotal,
  });

  /// Sum of all items before adjustments.
  final Money itemsSubtotal;

  /// Resolved bill-level discount (non-positive).
  final Money discountTotal;

  /// Resolved bill-level tip (non-negative).
  final Money tipTotal;

  /// Final total: `itemsSubtotal + discountTotal + tipTotal`.
  final Money grandTotal;
}

/// Validates structural, currency, claim, and adjustment invariants of [bill].
///
/// Returns either a [ValidationFailure] or the pre-resolved
/// [ValidatedBillTotals].
({ValidationFailure? failure, ValidatedBillTotals? totals})
    validateBillForSplit(
  Bill bill, {
  required bool enforcePerUnitLimits,
}) {
  if (bill.currencyCode.length != 3) {
    return (
      failure: ValidationFailure(
        message: 'Código de moneda inválido: ${bill.currencyCode}.',
        code: 'invalid_currency',
      ),
      totals: null,
    );
  }

  final reported = bill.receiptReportedTotal;
  if (reported != null) {
    if (reported.currencyCode != bill.currencyCode) {
      return (
        failure: const ValidationFailure(
          message:
              'El total del ticket no coincide con la moneda de la cuenta.',
          code: 'currency_mismatch',
        ),
        totals: null,
      );
    }
    if (reported.isNegative) {
      return (
        failure: const ValidationFailure(
          message: 'El total del ticket no puede ser negativo.',
          code: 'negative_receipt_total',
        ),
        totals: null,
      );
    }
  }

  final itemById = <String, BillItem>{};
  var itemsSubtotalCents = 0;

  for (final item in bill.items) {
    if (item.id.trim().isEmpty) {
      return (
        failure: const ValidationFailure(
          message: 'Cada artículo debe tener un identificador válido.',
          code: 'invalid_item_id',
        ),
        totals: null,
      );
    }
    if (itemById.containsKey(item.id)) {
      return (
        failure: ValidationFailure(
          message: 'Identificador de artículo duplicado: ${item.id}.',
          code: 'duplicate_item_id',
        ),
        totals: null,
      );
    }
    if (item.quantity <= 0) {
      return (
        failure: ValidationFailure(
          message: 'La cantidad de "${item.name}" debe ser mayor que 0.',
          code: 'invalid_quantity',
        ),
        totals: null,
      );
    }
    if (item.totalPrice.currencyCode != bill.currencyCode) {
      return (
        failure: ValidationFailure(
          message:
              'La moneda de "${item.name}" (${item.totalPrice.currencyCode}) '
              'no coincide con ${bill.currencyCode}.',
          code: 'currency_mismatch',
        ),
        totals: null,
      );
    }
    if (item.totalPrice.isNegative) {
      return (
        failure: ValidationFailure(
          message: 'El precio de "${item.name}" no puede ser negativo.',
          code: 'negative_item_price',
        ),
        totals: null,
      );
    }
    itemById[item.id] = item;
    itemsSubtotalCents += item.totalPrice.cents;
  }

  final participantIds = <String>{};
  for (final participant in bill.participants) {
    if (participant.id.trim().isEmpty) {
      return (
        failure: const ValidationFailure(
          message: 'Cada comensal debe tener un identificador válido.',
          code: 'invalid_participant_id',
        ),
        totals: null,
      );
    }
    if (!participantIds.add(participant.id)) {
      return (
        failure: ValidationFailure(
          message: 'Identificador de comensal duplicado: ${participant.id}.',
          code: 'duplicate_participant_id',
        ),
        totals: null,
      );
    }
  }

  final seenClaimPairs = <(String, String)>{};
  final claimedSharesByItem = <String, int>{};

  for (final claim in bill.claims) {
    if (!itemById.containsKey(claim.itemId)) {
      return (
        failure: ValidationFailure(
          message: 'La asignación referencia un artículo inexistente: '
              '${claim.itemId}.',
          code: 'unknown_item_claim',
        ),
        totals: null,
      );
    }
    if (!participantIds.contains(claim.participantId)) {
      return (
        failure: ValidationFailure(
          message: 'La asignación referencia un comensal inexistente: '
              '${claim.participantId}.',
          code: 'unknown_participant_claim',
        ),
        totals: null,
      );
    }
    if (claim.shares <= 0) {
      return (
        failure: const ValidationFailure(
          message: 'Las participaciones de una asignación deben ser >= 1.',
          code: 'invalid_claim_shares',
        ),
        totals: null,
      );
    }
    if (!seenClaimPairs.add((claim.itemId, claim.participantId))) {
      return (
        failure: ValidationFailure(
          message: 'Asignación duplicada para artículo ${claim.itemId} y '
              'comensal ${claim.participantId}.',
          code: 'duplicate_claim',
        ),
        totals: null,
      );
    }
    claimedSharesByItem[claim.itemId] =
        (claimedSharesByItem[claim.itemId] ?? 0) + claim.shares;
  }

  if (enforcePerUnitLimits) {
    for (final entry in claimedSharesByItem.entries) {
      final item = itemById[entry.key]!;
      if (item.allocationMode == ItemAllocationMode.perUnit &&
          item.quantity > 1 &&
          entry.value > item.quantity) {
        return (
          failure: ValidationFailure(
            message: 'Las unidades asignadas (${entry.value}) superan la '
                'cantidad disponible (${item.quantity}) en "${item.name}".',
            code: 'exceeds_item_quantity',
          ),
          totals: null,
        );
      }
    }
  }

  final itemsSubtotal = Money.fromCents(
    itemsSubtotalCents,
    currencyCode: bill.currencyCode,
  );

  final discountResult = _validateAndResolveDiscount(
    bill.discount,
    itemsSubtotal: itemsSubtotal,
    currencyCode: bill.currencyCode,
  );
  if (discountResult.failure != null) {
    return (failure: discountResult.failure, totals: null);
  }
  final discountTotal = discountResult.resolved!;

  final tipBase = bill.tipAfterDiscount
      ? itemsSubtotal + discountTotal
      : itemsSubtotal;
  final tipResult = _validateAndResolveTip(
    bill.tip,
    baseAmount: tipBase,
    currencyCode: bill.currencyCode,
  );
  if (tipResult.failure != null) {
    return (failure: tipResult.failure, totals: null);
  }
  final tipTotal = tipResult.resolved!;

  final grandTotal = itemsSubtotal + discountTotal + tipTotal;

  return (
    failure: null,
    totals: ValidatedBillTotals(
      itemsSubtotal: itemsSubtotal,
      discountTotal: discountTotal,
      tipTotal: tipTotal,
      grandTotal: grandTotal,
    ),
  );
}

({ValidationFailure? failure, Money? resolved}) _validateAndResolveDiscount(
  BillAdjustment? discount, {
  required Money itemsSubtotal,
  required String currencyCode,
}) {
  if (discount == null) {
    return (failure: null, resolved: Money.zero(currencyCode: currencyCode));
  }
  if (discount.kind != AdjustmentKind.discount) {
    return (
      failure: const ValidationFailure(
        message: 'El ajuste de descuento debe tener tipo discount.',
        code: 'invalid_discount_kind',
      ),
      resolved: null,
    );
  }

  switch (discount) {
    case PercentageAdjustment(:final basisPoints):
      if (basisPoints < 0 ||
          basisPoints > Money.basisPointsPerHundredPercent) {
        return (
          failure: const ValidationFailure(
            message: 'El descuento porcentual debe estar entre 0 % y 100 %.',
            code: 'invalid_discount_percentage',
          ),
          resolved: null,
        );
      }
    case FixedAmountAdjustment(:final amount):
      if (amount.currencyCode != currencyCode) {
        return (
          failure: const ValidationFailure(
            message: 'La moneda del descuento no coincide con la cuenta.',
            code: 'currency_mismatch',
          ),
          resolved: null,
        );
      }
      if (amount.isNegative) {
        return (
          failure: const ValidationFailure(
            message: 'El importe del descuento no puede ser negativo.',
            code: 'negative_discount',
          ),
          resolved: null,
        );
      }
  }

  final resolved = discount.resolve(itemsSubtotal);
  if (resolved.abs > itemsSubtotal) {
    return (
      failure: const ValidationFailure(
        message: 'El descuento no puede superar el subtotal de la cuenta.',
        code: 'discount_exceeds_subtotal',
      ),
      resolved: null,
    );
  }

  return (failure: null, resolved: resolved);
}

({ValidationFailure? failure, Money? resolved}) _validateAndResolveTip(
  BillAdjustment? tip, {
  required Money baseAmount,
  required String currencyCode,
}) {
  if (tip == null) {
    return (failure: null, resolved: Money.zero(currencyCode: currencyCode));
  }
  if (tip.kind != AdjustmentKind.tip) {
    return (
      failure: const ValidationFailure(
        message: 'El ajuste de propina debe tener tipo tip.',
        code: 'invalid_tip_kind',
      ),
      resolved: null,
    );
  }

  switch (tip) {
    case PercentageAdjustment(:final basisPoints):
      if (basisPoints < 0) {
        return (
          failure: const ValidationFailure(
            message: 'La propina porcentual no puede ser negativa.',
            code: 'negative_tip_percentage',
          ),
          resolved: null,
        );
      }
    case FixedAmountAdjustment(:final amount):
      if (amount.currencyCode != currencyCode) {
        return (
          failure: const ValidationFailure(
            message: 'La moneda de la propina no coincide con la cuenta.',
            code: 'currency_mismatch',
          ),
          resolved: null,
        );
      }
      if (amount.isNegative) {
        return (
          failure: const ValidationFailure(
            message: 'El importe de la propina no puede ser negativo.',
            code: 'negative_tip',
          ),
          resolved: null,
        );
      }
  }

  return (failure: null, resolved: tip.resolve(baseAmount));
}
