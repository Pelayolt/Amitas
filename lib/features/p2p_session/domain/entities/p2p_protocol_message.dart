import 'package:amitas/core/money/money.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill_adjustment.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill_item.dart';
import 'package:meta/meta.dart';

/// Declarative, idempotent claim action sent inside `SET_CLAIM` or queued in
/// `JOIN.pendingActions` after temporary disconnections.
///
/// Prohibits `toggle` commands: always specifies the desired [selected] state
/// and integer [shares] so replaying after reconnect yields identical state.
@immutable
final class DeclarativeClaimAction {
  /// Creates a [DeclarativeClaimAction].
  const DeclarativeClaimAction({
    required this.actionId,
    required this.itemId,
    required this.selected,
    this.shares = 1,
  });

  /// Parses a JSON map representing a `SET_CLAIM` payload.
  factory DeclarativeClaimAction.fromJson(Map<String, Object?> json) {
    final actionId = (json['actionId'] as String?)?.trim() ?? '';
    final itemId = (json['itemId'] as String?)?.trim() ?? '';
    final selected = json['selected'];
    final sharesRaw = json['shares'];
    if (actionId.isEmpty || itemId.isEmpty || selected is! bool) {
      throw const FormatException('Invalid SET_CLAIM action fields.');
    }
    final shares = sharesRaw is int ? sharesRaw : 1;
    return DeclarativeClaimAction(
      actionId: actionId,
      itemId: itemId,
      selected: selected,
      shares: shares,
    );
  }

  /// Unique client-generated UUID used for idempotent deduplication and ACKs.
  final String actionId;

  /// Target [BillItem] identifier.
  final String itemId;

  /// Desired selection state (`true` = claim [shares], `false` = unclaim).
  final bool selected;

  /// Desired positive shares/unit count when [selected] is `true`.
  final int shares;

  /// Serializes this action into the wire JSON format.
  Map<String, Object?> toJson() => <String, Object?>{
        'type': 'SET_CLAIM',
        'actionId': actionId,
        'itemId': itemId,
        'selected': selected,
        'shares': shares,
      };

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is DeclarativeClaimAction &&
        other.actionId == actionId &&
        other.itemId == itemId &&
        other.selected == selected &&
        other.shares == shares;
  }

  @override
  int get hashCode => Object.hash(actionId, itemId, selected, shares);
}

/// Sealed hierarchy of all application-level JSON messages exchanged over
/// WebRTC `RTCDataChannel` between Guest and Host.
@immutable
sealed class P2pProtocolMessage {
  /// Creates a [P2pProtocolMessage].
  const P2pProtocolMessage();

  /// Parses an incoming wire JSON map from a guest peer.
  static P2pProtocolMessage parseInbound(Map<String, Object?> json) {
    final type = json['type'] as String?;
    return switch (type) {
      'JOIN' => JoinMessage.fromJson(json),
      'SET_CLAIM' => SetClaimMessage(DeclarativeClaimAction.fromJson(json)),
      'UPDATE_PROFILE' => UpdateProfileMessage.fromJson(json),
      'CLAIM_PROFILE' => ClaimProfileMessage.fromJson(json),
      'LOCK_BILL' => LockBillMessage.fromJson(json),
      'ACTION_REJECTED' => ActionRejectedMessage.fromJson(json),
      _ => throw FormatException('Unknown P2P protocol message type: $type'),
    };
  }

  /// Serializes this message into a wire JSON map.
  Map<String, Object?> toJson();
}

/// Guest -> Host handshake carrying private [clientId], display profile, and
/// any queued offline [pendingActions].
final class JoinMessage extends P2pProtocolMessage {
  /// Creates a [JoinMessage].
  JoinMessage({
    required this.clientId,
    required this.name,
    required this.colorIndex,
    List<DeclarativeClaimAction> pendingActions = const [],
  }) : pendingActions =
            List<DeclarativeClaimAction>.unmodifiable(pendingActions);

  /// Parses a [JoinMessage] from wire JSON.
  factory JoinMessage.fromJson(Map<String, Object?> json) {
    final clientId = (json['clientId'] as String?)?.trim() ?? '';
    if (clientId.isEmpty) {
      throw const FormatException('JOIN requires a non-empty clientId.');
    }
    final name = (json['name'] as String?)?.trim() ?? '';
    final colorIndex =
        json['colorIndex'] is int ? json['colorIndex']! as int : 0;
    final rawActions = (json['pendingActions'] as List<Object?>?) ?? const [];
    final actions = [
      for (final raw in rawActions)
        if (raw is Map<String, Object?>) DeclarativeClaimAction.fromJson(raw),
    ];
    return JoinMessage(
      clientId: clientId,
      name: name,
      colorIndex: colorIndex,
      pendingActions: actions,
    );
  }

  /// Private guest UUID v4 stored in `localStorage` (NEVER rebroadcast).
  final String clientId;

  /// Chosen display name.
  final String name;

  /// Chosen avatar palette color index.
  final int colorIndex;

  /// Declarative claims queued while disconnected or before handshake finished.
  final List<DeclarativeClaimAction> pendingActions;

  @override
  Map<String, Object?> toJson() => <String, Object?>{
        'type': 'JOIN',
        'clientId': clientId,
        'name': name,
        'colorIndex': colorIndex,
        'pendingActions': [for (final a in pendingActions) a.toJson()],
      };
}

/// Guest -> Host declarative claim update.
final class SetClaimMessage extends P2pProtocolMessage {
  /// Creates a [SetClaimMessage].
  const SetClaimMessage(this.action);

  /// Underlying declarative claim payload.
  final DeclarativeClaimAction action;

  @override
  Map<String, Object?> toJson() => action.toJson();
}

/// Guest -> Host profile rename or color update.
final class UpdateProfileMessage extends P2pProtocolMessage {
  /// Creates an [UpdateProfileMessage].
  const UpdateProfileMessage({
    required this.name,
    required this.colorIndex,
  });

  /// Parses an [UpdateProfileMessage] from wire JSON.
  factory UpdateProfileMessage.fromJson(Map<String, Object?> json) {
    return UpdateProfileMessage(
      name: (json['name'] as String?)?.trim() ?? '',
      colorIndex: json['colorIndex'] is int ? json['colorIndex']! as int : 0,
    );
  }

  /// Updated display name.
  final String name;

  /// Updated avatar color index.
  final int colorIndex;

  @override
  Map<String, Object?> toJson() => <String, Object?>{
        'type': 'UPDATE_PROFILE',
        'name': name,
        'colorIndex': colorIndex,
      };
}

/// Guest -> Host request to reclaim a disconnected participant profile when
/// switching from WhatsApp's in-app browser to Safari/Chrome without
/// `localStorage`.
final class ClaimProfileMessage extends P2pProtocolMessage {
  /// Creates a [ClaimProfileMessage].
  const ClaimProfileMessage({
    required this.clientId,
    required this.targetPublicId,
  });

  /// Parses a [ClaimProfileMessage] from wire JSON.
  factory ClaimProfileMessage.fromJson(Map<String, Object?> json) {
    final clientId = (json['clientId'] as String?)?.trim() ?? '';
    final targetPublicId = (json['targetPublicId'] as String?)?.trim() ?? '';
    if (clientId.isEmpty || targetPublicId.isEmpty) {
      throw const FormatException(
        'CLAIM_PROFILE requires clientId and targetPublicId.',
      );
    }
    return ClaimProfileMessage(
      clientId: clientId,
      targetPublicId: targetPublicId,
    );
  }

  /// New browser's private UUID v4.
  final String clientId;

  /// Public ID (e.g. `p_2`) of the disconnected participant being recovered.
  final String targetPublicId;

  @override
  Map<String, Object?> toJson() => <String, Object?>{
        'type': 'CLAIM_PROFILE',
        'clientId': clientId,
        'targetPublicId': targetPublicId,
      };
}

/// Public-safe participant entry inside [StateSyncMessage] (never contains
/// private `clientId`).
@immutable
final class PublicParticipantSnapshot {
  /// Creates a [PublicParticipantSnapshot].
  const PublicParticipantSnapshot({
    required this.publicId,
    required this.name,
    required this.colorIndex,
    required this.isHost,
    required this.connected,
  });

  /// Short public ID (e.g. `p_1`, `p_2`).
  final String publicId;

  /// Display name.
  final String name;

  /// Palette color index.
  final int colorIndex;

  /// Whether this diner is the Host.
  final bool isHost;

  /// Live transport connection presence (`false` allows profile recovery).
  final bool connected;

  /// Serializes to public wire JSON.
  Map<String, Object?> toJson() => <String, Object?>{
        'publicId': publicId,
        'name': name,
        'colorIndex': colorIndex,
        'isHost': isHost,
        'connected': connected,
      };
}

/// Host -> Guest authoritative bill snapshot broadcast over `RTCDataChannel`.
///
/// Privacy invariant: NEVER contains any peer's private `clientId`.
final class StateSyncMessage extends P2pProtocolMessage {
  /// Creates a [StateSyncMessage].
  StateSyncMessage({
    required this.seq,
    required this.bill,
    required List<PublicParticipantSnapshot> participants,
    this.yourPublicId,
    List<String> ackedActionIds = const [],
  })  : participants =
            List<PublicParticipantSnapshot>.unmodifiable(participants),
        ackedActionIds = List<String>.unmodifiable(ackedActionIds);

  /// Monotonically increasing host state sequence number.
  final int seq;

  /// Authoritative bill state on the Host.
  final Bill bill;

  /// Public participant roster with connection presence flags.
  final List<PublicParticipantSnapshot> participants;

  /// Public ID assigned to the receiving guest peer (or `null` before join).
  final String? yourPublicId;

  /// Action IDs already applied on the Host so the guest can drop them from
  /// `pendingActions`.
  final List<String> ackedActionIds;

  @override
  Map<String, Object?> toJson() => <String, Object?>{
        'type': 'STATE_SYNC',
        'seq': seq,
        if (yourPublicId != null) 'yourPublicId': yourPublicId,
        if (ackedActionIds.isNotEmpty) 'ackedActionIds': ackedActionIds,
        'bill': <String, Object?>{
          'title': bill.title,
          'currencyCode': bill.currencyCode,
          'isLocked': bill.isLocked,
          'tipAfterDiscount': bill.tipAfterDiscount,
          'discount': _encodeAdjustment(bill.discount),
          'tip': _encodeAdjustment(bill.tip),
          'items': [
            for (final item in bill.items)
              <String, Object?>{
                'id': item.id,
                'name': item.name,
                'cents': item.totalPrice.cents,
                'qty': item.quantity,
                'mode': item.allocationMode == ItemAllocationMode.perUnit &&
                        item.quantity > 1
                    ? 'perUnit'
                    : 'shared',
              },
          ],
          'participants': [for (final p in participants) p.toJson()],
          'claims': [
            for (final c in bill.claims)
              <String, Object?>{
                'itemId': c.itemId,
                'publicId': c.participantId,
                'shares': c.shares,
              },
          ],
        },
      };

  static List<Object>? _encodeAdjustment(BillAdjustment? adj) {
    if (adj == null) return null;
    return switch (adj) {
      PercentageAdjustment(:final basisPoints) => <Object>['p', basisPoints],
      FixedAmountAdjustment(:final amount) => <Object>['f', amount.cents],
    };
  }
}

/// Host -> Guest immediate bill lock/unlock signal.
final class LockBillMessage extends P2pProtocolMessage {
  /// Creates a [LockBillMessage].
  const LockBillMessage({required this.locked});

  /// Parses a [LockBillMessage] from wire JSON.
  factory LockBillMessage.fromJson(Map<String, Object?> json) {
    return LockBillMessage(locked: (json['locked'] as bool?) ?? true);
  }

  /// Whether the bill is now frozen.
  final bool locked;

  @override
  Map<String, Object?> toJson() => <String, Object?>{
        'type': 'LOCK_BILL',
        'locked': locked,
      };
}

/// Host -> Guest rejection notification for an invalid or locked action.
final class ActionRejectedMessage extends P2pProtocolMessage {
  /// Creates an [ActionRejectedMessage].
  const ActionRejectedMessage({
    required this.actionId,
    required this.code,
    required this.message,
  });

  /// Parses an [ActionRejectedMessage] from wire JSON.
  factory ActionRejectedMessage.fromJson(Map<String, Object?> json) {
    return ActionRejectedMessage(
      actionId: (json['actionId'] as String?) ?? '',
      code: (json['code'] as String?) ?? 'action_rejected',
      message: (json['message'] as String?) ?? 'Acción rechazada.',
    );
  }

  /// Rejected action UUID (or empty for profile recovery rejections).
  final String actionId;

  /// Stable error code.
  final String code;

  /// Human-readable explanation.
  final String message;

  @override
  Map<String, Object?> toJson() => <String, Object?>{
        'type': 'ACTION_REJECTED',
        'actionId': actionId,
        'code': code,
        'message': message,
      };
}

/// Helper verifying currency invariants on protocol conversions.
typedef ProtocolMoney = Money;
