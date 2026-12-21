import 'package:amitas/core/error/failure.dart';
import 'package:amitas/core/money/money.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill_adjustment.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill_item.dart';
import 'package:meta/meta.dart';

/// Immutable UDF states for the receipt capture and line-editing flow.
@immutable
sealed class ReceiptScannerState {
  /// Creates a [ReceiptScannerState].
  const ReceiptScannerState();
}

/// Initial ready state inviting the user to photograph or select a receipt.
final class ReceiptScannerInitial extends ReceiptScannerState {
  /// Creates a [ReceiptScannerInitial].
  const ReceiptScannerInitial();
}

/// Loading state while on-device ML Kit OCR and coordinate parsing run.
final class ReceiptScannerScanning extends ReceiptScannerState {
  /// Creates a [ReceiptScannerScanning].
  const ReceiptScannerScanning({
    this.statusMessage = 'Leyendo ticket en local...',
  });

  /// Short status message shown over the progress indicator.
  final String statusMessage;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is ReceiptScannerScanning &&
        other.statusMessage == statusMessage;
  }

  @override
  int get hashCode => statusMessage.hashCode;
}

/// Editable receipt state containing parsed items, warnings, and totals.
final class ReceiptScannerLoaded extends ReceiptScannerState {
  /// Creates a [ReceiptScannerLoaded].
  ReceiptScannerLoaded({
    required this.title,
    required List<BillItem> items,
    this.currencyCode = Money.defaultCurrency,
    this.reportedTotal,
    this.detectedDiscount,
    this.sourceImagePath,
    List<String> warnings = const [],
  })  : items = List<BillItem>.unmodifiable(items),
        warnings = List<String>.unmodifiable(warnings);

  /// Editable bill/restaurant title.
  final String title;

  /// Editable list of line items extracted from the receipt.
  final List<BillItem> items;

  /// Currency code applied to all items.
  final String currencyCode;

  /// Optional printed total captured from the receipt.
  final Money? reportedTotal;

  /// Optional positive discount magnitude detected on the receipt.
  final Money? detectedDiscount;

  /// Optional local file path of the captured receipt photo so the user can
  /// zoom in and cross-check any line while reviewing OCR results.
  final String? sourceImagePath;

  /// Non-fatal OCR warnings shown above the editable list.
  final List<String> warnings;

  /// Sum of all currently listed items.
  Money get itemsSubtotal {
    var cents = 0;
    for (final item in items) {
      cents += item.totalPrice.cents;
    }
    return Money.fromCents(cents, currencyCode: currencyCode);
  }

  /// Net sum after subtracting [detectedDiscount] if present.
  Money get netItemsTotal {
    final discount = detectedDiscount;
    if (discount == null || discount.isZero) return itemsSubtotal;
    return itemsSubtotal - discount;
  }

  /// Signed discrepancy `netItemsTotal - reportedTotal`, or `null` if unknown.
  Money? get totalDiscrepancy {
    final reported = reportedTotal;
    if (reported == null || reported.currencyCode != currencyCode) return null;
    return netItemsTotal - reported;
  }

  /// Whether current edited items still differ from [reportedTotal].
  bool get hasDiscrepancy {
    final diff = totalDiscrepancy;
    return diff != null && !diff.isZero;
  }

  /// Converts the reviewed receipt into a domain [Bill].
  Bill toBill({
    required String id,
    required DateTime createdAt,
  }) {
    final discount = detectedDiscount;
    final cleanTitle = title.trim().isEmpty ? 'Cuenta' : title.trim();
    return Bill(
      id: id,
      title: cleanTitle,
      currencyCode: currencyCode,
      createdAt: createdAt,
      items: items,
      discount: (discount != null && discount.isPositive)
          ? FixedAmountAdjustment.discount(amount: discount)
          : null,
      receiptReportedTotal: reportedTotal,
    );
  }

  /// Returns an updated copy of this state.
  ReceiptScannerLoaded copyWith({
    String? title,
    List<BillItem>? items,
    String? currencyCode,
    Money? reportedTotal,
    bool clearReportedTotal = false,
    Money? detectedDiscount,
    bool clearDetectedDiscount = false,
    String? sourceImagePath,
    List<String>? warnings,
  }) {
    return ReceiptScannerLoaded(
      title: title ?? this.title,
      items: items ?? this.items,
      currencyCode: currencyCode ?? this.currencyCode,
      reportedTotal:
          clearReportedTotal ? null : (reportedTotal ?? this.reportedTotal),
      detectedDiscount: clearDetectedDiscount
          ? null
          : (detectedDiscount ?? this.detectedDiscount),
      sourceImagePath: sourceImagePath ?? this.sourceImagePath,
      warnings: warnings ?? this.warnings,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is ReceiptScannerLoaded &&
        other.title == title &&
        _listEquals(other.items, items) &&
        other.currencyCode == currencyCode &&
        other.reportedTotal == reportedTotal &&
        other.detectedDiscount == detectedDiscount &&
        other.sourceImagePath == sourceImagePath &&
        _listEquals(other.warnings, warnings);
  }

  @override
  int get hashCode => Object.hash(
        title,
        Object.hashAll(items),
        currencyCode,
        reportedTotal,
        detectedDiscount,
        sourceImagePath,
        Object.hashAll(warnings),
      );

  static bool _listEquals<E>(List<E> a, List<E> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

/// Error state surfaced when image capture or OCR parsing fails.
final class ReceiptScannerError extends ReceiptScannerState {
  /// Creates a [ReceiptScannerError].
  const ReceiptScannerError(this.failure);

  /// Typed failure explaining what went wrong.
  final Failure failure;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is ReceiptScannerError && other.failure == failure;
  }

  @override
  int get hashCode => failure.hashCode;
}
