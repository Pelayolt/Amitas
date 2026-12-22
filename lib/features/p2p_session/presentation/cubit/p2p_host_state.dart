import 'package:amitas/core/error/failure.dart';
import 'package:amitas/features/p2p_session/domain/entities/guest_invite_link.dart';
import 'package:amitas/features/p2p_session/domain/repositories/p2p_host_session_repository.dart';
import 'package:meta/meta.dart';

/// Real-time transport health shown on the QR button and embedded QR sheet.
enum P2pHealthStatus {
  /// Host session has not been started yet (red indicator).
  inactive,

  /// Opening Nostr relays or renegotiating ICE after background resume
  /// (yellow/amber indicator).
  connecting,

  /// Genuinely active: at least one ready Nostr relay OR at least one open
  /// WebRTC guest DataChannel (green indicator).
  live,

  /// Started/errored, but currently 0 ready relays and 0 connected guests
  /// (red indicator).
  offline,
}

/// Immutable UDF states for the live WebRTC star-topology Host session.
@immutable
sealed class P2pHostState {
  /// Creates a [P2pHostState].
  const P2pHostState();

  /// Derives the truthful real-time [P2pHealthStatus] for UI indicators.
  P2pHealthStatus get healthStatus => switch (this) {
        P2pHostInactive() => P2pHealthStatus.inactive,
        P2pHostStarting() => P2pHealthStatus.connecting,
        P2pHostError() => P2pHealthStatus.offline,
        P2pHostActive(:final snapshot) => snapshot.isReconnecting
            ? P2pHealthStatus.connecting
            : (snapshot.connectedRelayCount > 0 ||
                    snapshot.connectedGuestCount > 0)
                ? P2pHealthStatus.live
                : P2pHealthStatus.offline,
      };
}

/// Offline single-device mode (Mode 1); no P2P host session is running.
final class P2pHostInactive extends P2pHostState {
  /// Creates a [P2pHostInactive].
  const P2pHostInactive();
}

/// Opening Nostr relays and preparing the collaborative room.
///
/// Carries the pending [inviteLink] immediately so the QR sheet always uses
/// the exact same `roomId` and `secretKey` as the Host signaling session.
final class P2pHostStarting extends P2pHostState {
  /// Creates a [P2pHostStarting].
  const P2pHostStarting({
    this.inviteLink,
    this.baseUrl,
  });

  /// Pending room invite link already bound to this Host session.
  final GuestInviteLink? inviteLink;

  /// Configured static GitHub Pages URL for `/web_guest`.
  final String? baseUrl;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is P2pHostStarting &&
        other.inviteLink == inviteLink &&
        other.baseUrl == baseUrl;
  }

  @override
  int get hashCode => Object.hash(inviteLink, baseUrl);
}

/// Live collaborative table session active on the Flutter Host.
final class P2pHostActive extends P2pHostState {
  /// Creates a [P2pHostActive].
  const P2pHostActive({
    required this.snapshot,
    required this.baseUrl,
  });

  /// Authoritative snapshot of room credentials, bill, and connected peers.
  final P2pHostSessionSnapshot snapshot;

  /// Configured static GitHub Pages URL for `/web_guest`.
  final String baseUrl;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is P2pHostActive &&
        other.snapshot == snapshot &&
        other.baseUrl == baseUrl;
  }

  @override
  int get hashCode => Object.hash(snapshot, baseUrl);
}

/// Error state when starting or resuming a P2P host session fails.
final class P2pHostError extends P2pHostState {
  /// Creates a [P2pHostError].
  const P2pHostError(this.failure);

  /// Typed P2P or validation failure.
  final Failure failure;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is P2pHostError && other.failure == failure;
  }

  @override
  int get hashCode => failure.hashCode;
}
