import 'package:amitas/core/money/money.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill_adjustment.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill_item.dart';
import 'package:meta/meta.dart';

/// Compact stateless wire representation of a [Bill] embedded inside the URL
/// `#data=` fragment (schema v1).
///
/// Uses minimal single-letter keys and integer cents (zero floating-point)
/// so QR codes stay compact and scan reliably in dim restaurant lighting.
@immutable
final class StatelessBillPayload {
  /// Creates a [StatelessBillPayload].
  StatelessBillPayload({
    required this.title,
    required this.currencyCode,
    required List<BillItem> items,
    this.discount,
    this.tip,
    this.tipAfterDiscount = true,
    this.version = currentSchemaVersion,
  }) : items = List<BillItem>.unmodifiable(items);

  /// Extracts a [StatelessBillPayload] from a domain [Bill].
  factory StatelessBillPayload.fromBill(Bill bill) {
    return StatelessBillPayload(
      title: bill.title,
      currencyCode: bill.currencyCode,
      items: bill.items,
      discount: bill.discount,
      tip: bill.tip,
      tipAfterDiscount: bill.tipAfterDiscount,
    );
  }

  /// Decodes a wire JSON map produced by Dart or `/web_guest` back into a
  /// [StatelessBillPayload].
  factory StatelessBillPayload.fromCompactJson(Map<String, Object?> map) {
    final version = (map['v'] as int?) ?? currentSchemaVersion;
    if (version != currentSchemaVersion) {
      throw FormatException('Unsupported payload schema version: $version');
    }

    final title = (map['t'] as String?)?.trim();
    final currency =
        ((map['c'] as String?) ?? Money.defaultCurrency).toUpperCase();
    if (currency.length != 3) {
      throw FormatException('Invalid currency code: $currency');
    }

    final rawItems = map['i'];
    if (rawItems is! List<Object?>) {
      throw const FormatException('Missing items list in stateless payload.');
    }

    final items = <BillItem>[];
    for (final entry in rawItems) {
      if (entry is! List<Object?> || entry.length < 4) {
        throw const FormatException('Invalid compact item tuple.');
      }
      final id = entry[0]! as String;
      final name = entry[1]! as String;
      final cents = entry[2]! as int;
      final qty = entry[3]! as int;
      final modeCode = entry.length >= 5 ? (entry[4] as int? ?? 0) : 0;
      if (cents < 0 || qty < 1) {
        throw const FormatException('Negative price or invalid quantity.');
      }
      items.add(
        BillItem(
          id: id,
          name: name,
          totalPrice: Money.fromCents(cents, currencyCode: currency),
          quantity: qty,
          allocationMode: modeCode == 1
              ? ItemAllocationMode.perUnit
              : ItemAllocationMode.shared,
        ),
      );
    }

    final tipAfterDiscount = (map['ta'] as int?) != 0;

    return StatelessBillPayload(
      version: version,
      title: (title == null || title.isEmpty) ? 'Cuenta' : title,
      currencyCode: currency,
      items: items,
      discount: _decodeCompactAdjustment(
        map['d'],
        kind: AdjustmentKind.discount,
        currency: currency,
      ),
      tip: _decodeCompactAdjustment(
        map['p'],
        kind: AdjustmentKind.tip,
        currency: currency,
      ),
      tipAfterDiscount: tipAfterDiscount,
    );
  }

  /// Current wire schema version.
  static const int currentSchemaVersion = 1;

  /// Wire schema version.
  final int version;

  /// Display title of the receipt.
  final String title;

  /// Three-letter ISO 4217 currency code.
  final String currencyCode;

  /// Ordered list of bill items.
  final List<BillItem> items;

  /// Optional bill-level discount.
  final BillAdjustment? discount;

  /// Optional bill-level tip.
  final BillAdjustment? tip;

  /// Whether percentage tips apply after discount (`true` by default).
  final bool tipAfterDiscount;

  /// Serializes this payload into the minimal Dart <-> JS JSON map.
  Map<String, Object?> toCompactJson() {
    final map = <String, Object?>{
      'v': version,
      't': title,
      'c': currencyCode,
      'i': [
        for (final item in items)
          <Object>[
            item.id,
            item.name,
            item.totalPrice.cents,
            item.quantity,
            if (item.allocationMode == ItemAllocationMode.perUnit &&
                item.quantity > 1)
              1
            else
              0,
          ],
      ],
    };

    final encodedDiscount = _encodeCompactAdjustment(discount);
    if (encodedDiscount != null) {
      map['d'] = encodedDiscount;
    }

    final encodedTip = _encodeCompactAdjustment(tip);
    if (encodedTip != null) {
      map['p'] = encodedTip;
    }

    if (!tipAfterDiscount) {
      map['ta'] = 0;
    }

    return map;
  }

  /// Reconstructs a domain [Bill] from this stateless payload.
  Bill toBill({
    required String id,
    required DateTime createdAt,
  }) {
    return Bill(
      id: id,
      title: title,
      currencyCode: currencyCode,
      createdAt: createdAt,
      items: items,
      discount: discount,
      tip: tip,
      tipAfterDiscount: tipAfterDiscount,
    );
  }

  static List<Object>? _encodeCompactAdjustment(BillAdjustment? adjustment) {
    if (adjustment == null) return null;
    return switch (adjustment) {
      PercentageAdjustment(:final basisPoints) => <Object>['p', basisPoints],
      FixedAmountAdjustment(:final amount) => <Object>['f', amount.cents],
    };
  }

  static BillAdjustment? _decodeCompactAdjustment(
    Object? raw, {
    required AdjustmentKind kind,
    required String currency,
  }) {
    if (raw == null) return null;
    if (raw is! List<Object?> || raw.length != 2) {
      throw const FormatException('Invalid compact adjustment tuple.');
    }
    final type = raw[0]! as String;
    final value = raw[1]! as int;
    if (value < 0) {
      throw const FormatException('Negative adjustment value.');
    }
    return switch (type) {
      'p' => PercentageAdjustment(kind: kind, basisPoints: value),
      'f' => FixedAmountAdjustment(
          kind: kind,
          amount: Money.fromCents(value, currencyCode: currency),
        ),
      _ => throw FormatException('Unknown adjustment type: $type'),
    };
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is StatelessBillPayload &&
        other.version == version &&
        other.title == title &&
        other.currencyCode == currencyCode &&
        _listEquals(other.items, items) &&
        other.discount == discount &&
        other.tip == tip &&
        other.tipAfterDiscount == tipAfterDiscount;
  }

  @override
  int get hashCode => Object.hash(
        version,
        title,
        currencyCode,
        Object.hashAll(items),
        discount,
        tip,
        tipAfterDiscount,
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
