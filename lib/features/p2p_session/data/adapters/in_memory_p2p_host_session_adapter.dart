import 'dart:async';

import 'package:amitas/core/error/failure.dart';
import 'package:amitas/core/result/result.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill.dart';
import 'package:amitas/features/p2p_session/domain/entities/guest_invite_link.dart';
import 'package:amitas/features/p2p_session/domain/entities/p2p_protocol_message.dart';
import 'package:amitas/features/p2p_session/domain/repositories/p2p_host_session_repository.dart';
import 'package:amitas/features/p2p_session/domain/services/host_protocol_engine.dart';

/// Pure Dart in-memory [P2pHostSessionRepository] backed by the real
/// [HostProtocolEngine] for deterministic unit, Cubit, and widget tests
/// without native WebRTC sockets.
final class InMemoryP2pHostSessionAdapter implements P2pHostSessionRepository {
  /// Creates an [InMemoryP2pHostSessionAdapter].
  InMemoryP2pHostSessionAdapter();

  final StreamController<P2pHostSessionSnapshot> _controller =
      StreamController<P2pHostSessionSnapshot>.broadcast();

  /// Recorded outbound messages per `peerId` for assertions in tests.
  final Map<String, List<Map<String, Object?>>> sentToPeer = {};

  /// Number of times `resumeHosting` was invoked (lifecycle test helper).
  int resumeCallCount = 0;

  HostProtocolEngine? _engine;
  GuestInviteLink? _activeLink;
  bool _isHosting = false;

  /// Whether a session is currently active.
  bool get isHosting => _isHosting;

  @override
  Stream<P2pHostSessionSnapshot> get snapshots => _controller.stream;

  @override
  Future<Result<P2pHostSessionSnapshot, Failure>> startHosting({
    required GuestInviteLink inviteLink,
    required Bill initialBill,
  }) async {
    _activeLink = inviteLink;
    _engine = HostProtocolEngine(initialBill: initialBill);
    _isHosting = true;
    final snapshot = _buildSnapshot();
    _emit(snapshot);
    return Success(snapshot);
  }

  @override
  Future<Result<void, Failure>> syncHostBill(Bill updatedBill) async {
    final engine = _engine;
    if (engine == null) return const Success(null);
    final outcome = engine.updateHostBill(updatedBill);
    if (outcome.lockBroadcast != null) {
      for (final peerId in engine.connectedPeerIds) {
        _record(peerId, outcome.lockBroadcast!.toJson());
      }
    }
    if (outcome.shouldBroadcastSync) {
      _broadcastSync();
    }
    _emit(_buildSnapshot());
    return const Success(null);
  }

  @override
  Future<Result<void, Failure>> resumeHosting() async {
    if (!_isHosting || _engine == null) return const Success(null);
    resumeCallCount += 1;
    _emit(_buildSnapshot());
    return const Success(null);
  }

  @override
  Future<void> stopHosting() async {
    _isHosting = false;
    _engine = null;
    _activeLink = null;
  }

  /// Simulates receiving an inbound protocol [message] from a remote peer.
  void simulatePeerMessage({
    required String peerId,
    required P2pProtocolMessage message,
  }) {
    final engine = _engine;
    if (engine == null) return;
    final outcome = engine.handlePeerMessage(peerId: peerId, message: message);
    for (final rejection in outcome.rejections) {
      _record(peerId, rejection.toJson());
    }
    if (outcome.shouldBroadcastSync) {
      _broadcastSync(
        actingPeerId: peerId,
        ackedActionIds: outcome.ackedActionIds,
      );
    }
    _emit(_buildSnapshot());
  }

  /// Simulates a peer dropping its WebRTC channel.
  void simulatePeerDisconnect(String peerId) {
    final engine = _engine;
    if (engine == null) return;
    final outcome = engine.handlePeerDisconnected(peerId);
    if (outcome.shouldBroadcastSync) {
      _broadcastSync();
    }
    _emit(_buildSnapshot());
  }

  void _broadcastSync({
    String? actingPeerId,
    List<String> ackedActionIds = const [],
  }) {
    final engine = _engine!;
    for (final peerId in engine.connectedPeerIds) {
      final sync = engine.buildStateSyncForPeer(
        peerId,
        ackedActionIds: peerId == actingPeerId ? ackedActionIds : const [],
      );
      _record(peerId, sync.toJson());
    }
  }

  void _record(String peerId, Map<String, Object?> payload) {
    sentToPeer.putIfAbsent(peerId, () => <Map<String, Object?>>[]).add(payload);
  }

  P2pHostSessionSnapshot _buildSnapshot() {
    return P2pHostSessionSnapshot(
      inviteLink: _activeLink!,
      bill: _engine!.currentBill,
      connectedPublicIds: _engine!.connectedGuestPublicIds,
      connectedRelayCount: 3,
    );
  }

  void _emit(P2pHostSessionSnapshot snapshot) {
    if (!_controller.isClosed) {
      _controller.add(snapshot);
    }
  }
}
