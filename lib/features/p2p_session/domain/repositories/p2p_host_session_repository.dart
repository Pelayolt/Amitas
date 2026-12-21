import 'package:amitas/core/error/failure.dart';
import 'package:amitas/core/result/result.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill.dart';
import 'package:amitas/features/p2p_session/domain/entities/guest_invite_link.dart';
import 'package:meta/meta.dart';

/// Immutable snapshot of the live collaborative P2P Host session.
@immutable
final class P2pHostSessionSnapshot {
  /// Creates a [P2pHostSessionSnapshot].
  P2pHostSessionSnapshot({
    required this.inviteLink,
    required this.bill,
    required Set<String> connectedPublicIds,
    required this.connectedRelayCount,
    this.isReconnecting = false,
  }) : connectedPublicIds = Set<String>.unmodifiable(connectedPublicIds);

  /// Active invite link / QR credentials for the current room.
  final GuestInviteLink inviteLink;

  /// Latest authoritative [Bill] after merging local & guest claims.
  final Bill bill;

  /// Public IDs of guests with an open `RTCDataChannel`.
  final Set<String> connectedPublicIds;

  /// Number of Nostr signaling relays currently connected.
  final int connectedRelayCount;

  /// Whether the Host is currently performing a post-resume ICE renegotiation.
  final bool isReconnecting;

  /// Count of currently connected remote guest peers.
  int get connectedGuestCount => connectedPublicIds.length;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is P2pHostSessionSnapshot &&
        other.inviteLink == inviteLink &&
        other.bill == bill &&
        other.connectedPublicIds.length == connectedPublicIds.length &&
        other.connectedPublicIds.containsAll(connectedPublicIds) &&
        other.connectedRelayCount == connectedRelayCount &&
        other.isReconnecting == isReconnecting;
  }

  @override
  int get hashCode => Object.hash(
        inviteLink,
        bill,
        Object.hashAllUnordered(connectedPublicIds),
        connectedRelayCount,
        isReconnecting,
      );
}

/// Repository + Adapter contract decoupling the domain & presentation layers
/// from `flutter_webrtc`, `web_socket_channel`, and `wakelock_plus`.
abstract interface class P2pHostSessionRepository {
  /// Stream emitting updated session snapshots whenever peers connect,
  /// disconnect, or mutate claims via `RTCDataChannel`.
  Stream<P2pHostSessionSnapshot> get snapshots;

  /// Starts hosting a star-topology collaborative session for [initialBill]
  /// using the room credentials embedded in [inviteLink].
  Future<Result<P2pHostSessionSnapshot, Failure>> startHosting({
    required GuestInviteLink inviteLink,
    required Bill initialBill,
  });

  /// Pushes a local Host mutation (e.g. price edit, lock toggle, orphan split)
  /// to the authoritative engine and broadcasts `STATE_SYNC` to all peers.
  Future<Result<void, Failure>> syncHostBill(Bill updatedBill);

  /// Triggers fast Nostr reconnection + `HOST_RESUMED` ICE restart signaling
  /// when the Flutter app returns to foreground (`AppLifecycleState.resumed`).
  Future<Result<void, Failure>> resumeHosting();

  /// Tears down all peer connections, closes Nostr relays, and releases
  /// wake lock.
  Future<void> stopHosting();
}
