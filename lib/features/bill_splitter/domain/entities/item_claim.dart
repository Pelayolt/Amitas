import 'package:meta/meta.dart';

/// Declarative assignment of [shares] of a `BillItem` to a participant.
///
/// Mirrors the idempotent `SET_CLAIM` protocol: presence with positive
/// [shares] means the participant claims that weight/unit count; absence
/// means unselected.
@immutable
final class ItemClaim {
  /// Creates an [ItemClaim].
  const ItemClaim({
    required this.itemId,
    required this.participantId,
    this.shares = 1,
  });

  /// Identifier of the claimed `BillItem`.
  final String itemId;

  /// Public identifier of the claiming participant.
  final String participantId;

  /// Positive integer weight or unit count claimed on the item.
  final int shares;

  /// Returns a copy with updated fields.
  ItemClaim copyWith({
    String? itemId,
    String? participantId,
    int? shares,
  }) {
    return ItemClaim(
      itemId: itemId ?? this.itemId,
      participantId: participantId ?? this.participantId,
      shares: shares ?? this.shares,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is ItemClaim &&
        other.itemId == itemId &&
        other.participantId == participantId &&
        other.shares == shares;
  }

  @override
  int get hashCode => Object.hash(itemId, participantId, shares);

  @override
  String toString() =>
      'ItemClaim(itemId: $itemId, participantId: $participantId, '
      'shares: $shares)';
}
