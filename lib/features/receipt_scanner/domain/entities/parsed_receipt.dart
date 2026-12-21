import 'package:amitas/core/money/money.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill_adjustment.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill_item.dart';
import 'package:meta/meta.dart';

/// Structured domain result produced by parsing raw OCR receipt blocks.
@immutable
final class ParsedReceipt {
  /// Creates an immutable [ParsedReceipt].
  ParsedReceipt({
    required List<BillItem> items,
    this.currencyCode = Money.defaultCurrency,
    this.merchantName,
    this.reportedTotal,
    this.detectedDiscount,
    List<String> warnings = const [],
  })  : items = List<BillItem>.unmodifiable(items),
        warnings = List<String>.unmodifiable(warnings);

  /// Parsed receipt line items ready to edit and assign.
  final List<BillItem> items;

  /// Currency code applied to all extracted amounts.
  final String currencyCode;

  /// Optional merchant or restaurant name detected in the receipt header.
  final String? merchantName;

  /// Optional printed `TOTAL` detected on the receipt.
  final Money? reportedTotal;

  /// Optional positive magnitude of discount lines detected on the receipt
  /// (e.g. `DTO. -5,00 €` -> `Money.fromCents(500)`).
  final Money? detectedDiscount;

  /// Non-fatal parsing warnings (e.g. sum of items vs. printed total mismatch).
  final List<String> warnings;

  /// Sum of all parsed [items] before applying [detectedDiscount].
  Money get itemsSubtotal {
    var cents = 0;
    for (final item in items) {
      cents += item.totalPrice.cents;
    }
    return Money.fromCents(cents, currencyCode: currencyCode);
  }

  /// Net sum of [itemsSubtotal] minus [detectedDiscount] (if present).
  Money get netItemsTotal {
    final discount = detectedDiscount;
    if (discount == null || discount.isZero) return itemsSubtotal;
    return itemsSubtotal - discount;
  }

  /// Signed discrepancy `netItemsTotal - reportedTotal`, or `null` if no
  /// printed total was detected.
  Money? get totalDiscrepancy {
    final reported = reportedTotal;
    if (reported == null || reported.currencyCode != currencyCode) return null;
    return netItemsTotal - reported;
  }

  /// Whether a printed total was detected and differs from [netItemsTotal].
  bool get hasDiscrepancy {
    final diff = totalDiscrepancy;
    return diff != null && !diff.isZero;
  }

  /// Converts this parsed receipt into an editable domain [Bill].
  Bill toBill({
    required String id,
    required DateTime createdAt,
    String fallbackTitle = 'Cuenta',
  }) {
    final discount = detectedDiscount;
    final title = (merchantName != null && merchantName!.trim().isNotEmpty)
        ? merchantName!.trim()
        : fallbackTitle;

    return Bill(
      id: id,
      title: title,
      currencyCode: currencyCode,
      createdAt: createdAt,
      items: items,
      discount: (discount != null && discount.isPositive)
          ? FixedAmountAdjustment.discount(amount: discount)
          : null,
      receiptReportedTotal: reportedTotal,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is ParsedReceipt &&
        _listEquals(other.items, items) &&
        other.currencyCode == currencyCode &&
        other.merchantName == merchantName &&
        other.reportedTotal == reportedTotal &&
        other.detectedDiscount == detectedDiscount &&
        _listEquals(other.warnings, warnings);
  }

  @override
  int get hashCode => Object.hash(
        Object.hashAll(items),
        currencyCode,
        merchantName,
        reportedTotal,
        detectedDiscount,
        Object.hashAll(warnings),
      );

  @override
  String toString() =>
      'ParsedReceipt(merchant: $merchantName, items: ${items.length}, '
      'reportedTotal: $reportedTotal, discount: $detectedDiscount)';

  static bool _listEquals<E>(List<E> a, List<E> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}
