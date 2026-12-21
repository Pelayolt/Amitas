import 'package:amitas/core/error/failure.dart';
import 'package:amitas/features/p2p_session/domain/repositories/p2p_host_session_repository.dart';
import 'package:meta/meta.dart';

/// Immutable UDF states for the live WebRTC star-topology Host session.
@immutable
sealed class P2pHostState {
  /// Creates a [P2pHostState].
  const P2pHostState();
}

/// Offline single-device mode (Mode 1); no P2P host session is running.
final class P2pHostInactive extends P2pHostState {
  /// Creates a [P2pHostInactive].
  const P2pHostInactive();
}

/// Opening Nostr relays and preparing the collaborative room.
final class P2pHostStarting extends P2pHostState {
  /// Creates a [P2pHostStarting].
  const P2pHostStarting();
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
