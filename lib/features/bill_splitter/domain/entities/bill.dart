import 'package:amitas/core/money/money.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill_adjustment.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill_item.dart';
import 'package:amitas/features/bill_splitter/domain/entities/item_claim.dart';
import 'package:amitas/features/bill_splitter/domain/entities/participant.dart';
import 'package:meta/meta.dart';

/// Aggregate root representing a restaurant or shopping bill being split.
///
/// Immutable and 100 % pure Dart; acts as the single source of truth both
/// in offline mode and on the P2P host.
@immutable
final class Bill {
  /// Creates an immutable [Bill].
  Bill({
    required this.id,
    required this.createdAt,
    this.title = 'Cuenta',
    this.currencyCode = Money.defaultCurrency,
    List<BillItem> items = const [],
    List<Participant> participants = const [],
    List<ItemClaim> claims = const [],
    this.discount,
    this.tip,
    this.tipAfterDiscount = true,
    this.isLocked = false,
    this.receiptReportedTotal,
    this.p2pRoomId,
    this.p2pSecretKey,
  })  : items = List<BillItem>.unmodifiable(items),
        participants = List<Participant>.unmodifiable(participants),
        claims = List<ItemClaim>.unmodifiable(claims);

  /// Unique identifier of this bill.
  final String id;

  /// Human-readable title (e.g. restaurant or store name).
  final String title;

  /// Three-letter ISO 4217 currency code applied across this bill.
  final String currencyCode;

  /// Creation timestamp of the bill.
  final DateTime createdAt;

  /// Ordered list of receipt line items.
  final List<BillItem> items;

  /// Ordered list of diners participating in this bill.
  final List<Participant> participants;

  /// Active declarative claims mapping participants to items.
  final List<ItemClaim> claims;

  /// Optional bill-level discount applied proportionally.
  final BillAdjustment? discount;

  /// Optional bill-level tip applied proportionally.
  final BillAdjustment? tip;

  /// Whether a percentage [tip] is computed on the post-discount subtotal
  /// (`true`, standard in Spain) or on the pre-discount [itemsSubtotal].
  final bool tipAfterDiscount;

  /// Whether the host has frozen the bill to prevent further edits or claims.
  final bool isLocked;

  /// Optional printed "TOTAL" detected by OCR, useful to highlight parsing
  /// discrepancies against [itemsSubtotal].
  final Money? receiptReportedTotal;

  /// Stable collaborative P2P room ID bound to this bill so closing and
  /// reopening P2P always shares the exact same invite link.
  final String? p2pRoomId;

  /// Stable 256-bit Base64URL signaling secret key bound to this bill.
  final String? p2pSecretKey;

  /// Sum of all [items] totals in exact cents.
  Money get itemsSubtotal {
    var totalCents = 0;
    for (final item in items) {
      totalCents += item.totalPrice.cents;
    }
    return Money.fromCents(totalCents, currencyCode: currencyCode);
  }

  /// Signed difference `itemsSubtotal - receiptReportedTotal` if a printed
  /// total was captured with matching currency, or `null` otherwise.
  Money? get receiptTotalDiscrepancy {
    final reported = receiptReportedTotal;
    if (reported == null || reported.currencyCode != currencyCode) return null;
    return itemsSubtotal - reported;
  }

  /// Returns all active claims belonging to [itemId].
  List<ItemClaim> claimsForItem(String itemId) {
    return claims
        .where((claim) => claim.itemId == itemId)
        .toList(growable: false);
  }

  /// Returns the claimed shares for ([itemId], [participantId]), or `0` if
  /// unclaimed.
  int sharesFor({
    required String itemId,
    required String participantId,
  }) {
    for (final claim in claims) {
      if (claim.itemId == itemId && claim.participantId == participantId) {
        return claim.shares;
      }
    }
    return 0;
  }

  /// Finds an item by [itemId], or returns `null` if not found.
  BillItem? findItemById(String itemId) {
    for (final item in items) {
      if (item.id == itemId) return item;
    }
    return null;
  }

  /// Finds a participant by [participantId], or returns `null` if not found.
  Participant? findParticipantById(String participantId) {
    for (final participant in participants) {
      if (participant.id == participantId) return participant;
    }
    return null;
  }

  /// Returns a copy of this bill with the specified fields updated.
  Bill copyWith({
    String? id,
    String? title,
    String? currencyCode,
    DateTime? createdAt,
    List<BillItem>? items,
    List<Participant>? participants,
    List<ItemClaim>? claims,
    BillAdjustment? discount,
    bool clearDiscount = false,
    BillAdjustment? tip,
    bool clearTip = false,
    bool? tipAfterDiscount,
    bool? isLocked,
    Money? receiptReportedTotal,
    bool clearReceiptReportedTotal = false,
    String? p2pRoomId,
    String? p2pSecretKey,
  }) {
    return Bill(
      id: id ?? this.id,
      title: title ?? this.title,
      currencyCode: currencyCode ?? this.currencyCode,
      createdAt: createdAt ?? this.createdAt,
      items: items ?? this.items,
      participants: participants ?? this.participants,
      claims: claims ?? this.claims,
      discount: clearDiscount ? null : (discount ?? this.discount),
      tip: clearTip ? null : (tip ?? this.tip),
      tipAfterDiscount: tipAfterDiscount ?? this.tipAfterDiscount,
      isLocked: isLocked ?? this.isLocked,
      receiptReportedTotal: clearReceiptReportedTotal
          ? null
          : (receiptReportedTotal ?? this.receiptReportedTotal),
      p2pRoomId: p2pRoomId ?? this.p2pRoomId,
      p2pSecretKey: p2pSecretKey ?? this.p2pSecretKey,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is Bill &&
        other.id == id &&
        other.title == title &&
        other.currencyCode == currencyCode &&
        other.createdAt == createdAt &&
        _listEquals(other.items, items) &&
        _listEquals(other.participants, participants) &&
        _listEquals(other.claims, claims) &&
        other.discount == discount &&
        other.tip == tip &&
        other.tipAfterDiscount == tipAfterDiscount &&
        other.isLocked == isLocked &&
        other.receiptReportedTotal == receiptReportedTotal &&
        other.p2pRoomId == p2pRoomId &&
        other.p2pSecretKey == p2pSecretKey;
  }

  @override
  int get hashCode => Object.hash(
        id,
        title,
        currencyCode,
        createdAt,
        Object.hashAll(items),
        Object.hashAll(participants),
        Object.hashAll(claims),
        discount,
        tip,
        tipAfterDiscount,
        isLocked,
        receiptReportedTotal,
        p2pRoomId,
        p2pSecretKey,
      );

  @override
  String toString() =>
      'Bill(id: $id, title: $title, items: ${items.length}, '
      'participants: ${participants.length}, claims: ${claims.length}, '
      'isLocked: $isLocked)';

  static bool _listEquals<E>(List<E> a, List<E> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}
