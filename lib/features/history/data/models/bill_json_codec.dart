import 'dart:convert';

import 'package:amitas/core/money/money.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill_adjustment.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill_item.dart';
import 'package:amitas/features/bill_splitter/domain/entities/item_claim.dart';
import 'package:amitas/features/bill_splitter/domain/entities/participant.dart';

/// Deterministic JSON codec for persisting and hydrating the [Bill] aggregate
/// in local SQLite (Drift) without floating-point monetary fields.
final class BillJsonCodec {
  /// Creates a [BillJsonCodec].
  const BillJsonCodec();

  /// Encodes [bill] into a JSON string with all monetary values in exact cents.
  String encode(Bill bill) {
    return jsonEncode(<String, Object?>{
      'v': 1,
      'id': bill.id,
      'title': bill.title,
      'currency': bill.currencyCode,
      'createdAtMs': bill.createdAt.millisecondsSinceEpoch,
      'tipAfterDiscount': bill.tipAfterDiscount,
      'isLocked': bill.isLocked,
      'receiptReportedTotalCents': bill.receiptReportedTotal?.cents,
      'p2pRoomId': bill.p2pRoomId,
      'p2pSecretKey': bill.p2pSecretKey,
      'discount': _encodeAdjustment(bill.discount),
      'tip': _encodeAdjustment(bill.tip),
      'items': [
        for (final item in bill.items)
          <String, Object?>{
            'id': item.id,
            'name': item.name,
            'cents': item.totalPrice.cents,
            'qty': item.quantity,
            'mode': item.allocationMode.name,
          },
      ],
      'participants': [
        for (final p in bill.participants)
          <String, Object?>{
            'id': p.id,
            'name': p.name,
            'color': p.colorIndex,
            'host': p.isHost,
          },
      ],
      'claims': [
        for (final c in bill.claims)
          <String, Object?>{
            'itemId': c.itemId,
            'participantId': c.participantId,
            'shares': c.shares,
          },
      ],
    });
  }

  /// Decodes a stored JSON string back into an immutable [Bill].
  Bill decode(String rawJson) {
    final map = jsonDecode(rawJson) as Map<String, Object?>;
    final currency = (map['currency'] as String?) ?? Money.defaultCurrency;

    final itemsRaw = (map['items'] as List<Object?>?) ?? const [];
    final items = [
      for (final raw in itemsRaw)
        _decodeItem(raw! as Map<String, Object?>, currency),
    ];

    final participantsRaw = (map['participants'] as List<Object?>?) ?? const [];
    final participants = [
      for (final raw in participantsRaw)
        _decodeParticipant(raw! as Map<String, Object?>),
    ];

    final claimsRaw = (map['claims'] as List<Object?>?) ?? const [];
    final claims = [
      for (final raw in claimsRaw) _decodeClaim(raw! as Map<String, Object?>),
    ];

    final reportedCents = map['receiptReportedTotalCents'] as int?;

    return Bill(
      id: map['id']! as String,
      title: (map['title'] as String?) ?? 'Cuenta',
      currencyCode: currency,
      createdAt: DateTime.fromMillisecondsSinceEpoch(
        map['createdAtMs']! as int,
        isUtc: true,
      ),
      items: items,
      participants: participants,
      claims: claims,
      discount: _decodeAdjustment(
        map['discount'] as Map<String, Object?>?,
        currency,
      ),
      tip: _decodeAdjustment(
        map['tip'] as Map<String, Object?>?,
        currency,
      ),
      tipAfterDiscount: (map['tipAfterDiscount'] as bool?) ?? true,
      isLocked: (map['isLocked'] as bool?) ?? false,
      receiptReportedTotal: reportedCents != null
          ? Money.fromCents(reportedCents, currencyCode: currency)
          : null,
      p2pRoomId: map['p2pRoomId'] as String?,
      p2pSecretKey: map['p2pSecretKey'] as String?,
    );
  }

  static BillItem _decodeItem(Map<String, Object?> map, String currency) {
    final modeName = map['mode'] as String?;
    final mode = modeName == ItemAllocationMode.perUnit.name
        ? ItemAllocationMode.perUnit
        : ItemAllocationMode.shared;
    return BillItem(
      id: map['id']! as String,
      name: map['name']! as String,
      totalPrice: Money.fromCents(
        map['cents']! as int,
        currencyCode: currency,
      ),
      quantity: (map['qty'] as int?) ?? 1,
      allocationMode: mode,
    );
  }

  static Participant _decodeParticipant(Map<String, Object?> map) {
    return Participant(
      id: map['id']! as String,
      name: map['name']! as String,
      colorIndex: (map['color'] as int?) ?? 0,
      isHost: (map['host'] as bool?) ?? false,
    );
  }

  static ItemClaim _decodeClaim(Map<String, Object?> map) {
    return ItemClaim(
      itemId: map['itemId']! as String,
      participantId: map['participantId']! as String,
      shares: (map['shares'] as int?) ?? 1,
    );
  }

  static Map<String, Object?>? _encodeAdjustment(BillAdjustment? adjustment) {
    if (adjustment == null) return null;
    return switch (adjustment) {
      PercentageAdjustment(:final kind, :final basisPoints) =>
        <String, Object?>{
          'type': 'pct',
          'kind': kind.name,
          'bps': basisPoints,
        },
      FixedAmountAdjustment(:final kind, :final amount) => <String, Object?>{
          'type': 'fixed',
          'kind': kind.name,
          'cents': amount.cents,
        },
    };
  }

  static BillAdjustment? _decodeAdjustment(
    Map<String, Object?>? map,
    String currency,
  ) {
    if (map == null) return null;
    final kind = map['kind'] == AdjustmentKind.tip.name
        ? AdjustmentKind.tip
        : AdjustmentKind.discount;
    return switch (map['type']) {
      'pct' => PercentageAdjustment(
          kind: kind,
          basisPoints: map['bps']! as int,
        ),
      'fixed' => FixedAmountAdjustment(
          kind: kind,
          amount: Money.fromCents(
            map['cents']! as int,
            currencyCode: currency,
          ),
        ),
      _ => null,
    };
  }
}
