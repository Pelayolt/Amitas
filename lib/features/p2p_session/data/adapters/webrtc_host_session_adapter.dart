import 'dart:async';
import 'dart:convert';

import 'package:amitas/core/error/failure.dart';
import 'package:amitas/core/result/result.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill.dart';
import 'package:amitas/features/p2p_session/data/signaling/nostr_relay_signaling_client.dart';
import 'package:amitas/features/p2p_session/domain/entities/guest_invite_link.dart';
import 'package:amitas/features/p2p_session/domain/entities/p2p_protocol_message.dart';
import 'package:amitas/features/p2p_session/domain/repositories/p2p_host_session_repository.dart';
import 'package:amitas/features/p2p_session/domain/services/host_protocol_engine.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

/// Concrete star-topology [P2pHostSessionRepository] adapter backed by
/// `flutter_webrtc`, encrypted Nostr signaling, and `wakelock_plus`.
///
/// The Flutter Host acts as the Single Source of Truth while the table is open,
/// maintaining `Map<String, _GuestPeerTransport>` decoupled from domain
/// identities inside [HostProtocolEngine].
final class WebRtcHostSessionAdapter implements P2pHostSessionRepository {
  /// Creates a [WebRtcHostSessionAdapter].
  WebRtcHostSessionAdapter({
    required NostrRelaySignalingClient signalingClient,
  }) : _signaling = signalingClient;

  static const Map<String, Object?> _rtcConfig = <String, Object?>{
    'iceServers': [
      <String, Object?>{'urls': 'stun:stun.l.google.com:19302'},
      <String, Object?>{'urls': 'stun:stun1.l.google.com:19302'},
    ],
    'sdpSemantics': 'unified-plan',
  };

  final NostrRelaySignalingClient _signaling;
  final StreamController<P2pHostSessionSnapshot> _snapshotController =
      StreamController<P2pHostSessionSnapshot>.broadcast();

  final Map<String, _GuestPeerTransport> _peers = {};

  HostProtocolEngine? _engine;
  GuestInviteLink? _activeLink;
  StreamSubscription<Map<String, Object?>>? _signalSub;
  StreamSubscription<int>? _relayCountSub;
  int _resumeEpoch = 0;

  @override
  Stream<P2pHostSessionSnapshot> get snapshots => _snapshotController.stream;

  @override
  Future<Result<P2pHostSessionSnapshot, Failure>> startHosting({
    required GuestInviteLink inviteLink,
    required Bill initialBill,
  }) async {
    try {
      await stopHosting();

      _activeLink = inviteLink;
      _engine = HostProtocolEngine(initialBill: initialBill);

      await _enableWakelockSafely();

      _signalSub = _signaling.incomingSignals.listen(_handleIncomingSignal);
      _relayCountSub = _signaling.connectedRelayCountStream.listen(
        (_) => _emitSnapshot(),
      );

      await _signaling.connect(
        roomId: inviteLink.roomId,
        secretKeyBase64Url: inviteLink.secretKey,
      );

      final snapshot = _buildSnapshot();
      _emitSnapshot();
      return Success(snapshot);
    } on Object catch (error) {
      return Err(
        P2pFailure(
          message: 'No se pudo iniciar la mesa colaborativa P2P.',
          code: 'p2p_host_start_failed',
          cause: error,
        ),
      );
    }
  }

  @override
  Future<Result<void, Failure>> syncHostBill(Bill updatedBill) async {
    final engine = _engine;
    if (engine == null) return const Success(null);

    final outcome = engine.updateHostBill(updatedBill);
    if (outcome.lockBroadcast != null) {
      _broadcastRawToAll(outcome.lockBroadcast!.toJson());
    }
    if (outcome.shouldBroadcastSync) {
      _broadcastStateSync();
    }
    _emitSnapshot();
    return const Success(null);
  }

  @override
  Future<Result<void, Failure>> resumeHosting() async {
    final link = _activeLink;
    final engine = _engine;
    if (link == null || engine == null) return const Success(null);

    try {
      _emitSnapshot(isReconnecting: true);
      await _enableWakelockSafely();

      // Re-open Nostr signaling sockets that iOS/Android closed in background.
      await _signaling.connect(
        roomId: link.roomId,
        secretKeyBase64Url: link.secretKey,
      );

      // Tear down stale disconnected peer connections so guests can perform
      // a clean, fast ICE restart.
      final stalePeerIds = <String>[];
      for (final entry in _peers.entries) {
        final channelState = entry.value.channel?.state;
        if (channelState != RTCDataChannelState.RTCDataChannelOpen) {
          stalePeerIds.add(entry.key);
        }
      }
      for (final peerId in stalePeerIds) {
        await _closePeer(peerId);
      }

      // Broadcast encrypted HOST_RESUMED epoch so waiting guests immediately
      // initiate a fresh WebRTC Offer and drain their `pendingActions`.
      _resumeEpoch += 1;
      await _signaling.publishSignal(<String, Object?>{
        's': 'HOST_RESUMED',
        'epoch': _resumeEpoch,
      });

      _emitSnapshot();
      return const Success(null);
    } on Object catch (error) {
      _emitSnapshot();
      return Err(
        P2pFailure(
          message: 'Error al renegociar la mesa tras volver a la app.',
          code: 'p2p_host_resume_failed',
          cause: error,
        ),
      );
    }
  }

  @override
  Future<void> stopHosting() async {
    await _signalSub?.cancel();
    _signalSub = null;
    await _relayCountSub?.cancel();
    _relayCountSub = null;

    for (final peerId in _peers.keys.toList()) {
      await _closePeer(peerId, notifyEngine: false);
    }
    _peers.clear();

    await _signaling.disconnect();
    await _disableWakelockSafely();

    _engine = null;
    _activeLink = null;
  }

  Future<void> _handleIncomingSignal(Map<String, Object?> signal) async {
    final kind = signal['s'] as String?;
    switch (kind) {
      case 'OFFER':
        await _handleOffer(signal);
      case 'ICE':
        await _handleRemoteIce(signal);
      default:
        break;
    }
  }

  Future<void> _handleOffer(Map<String, Object?> signal) async {
    final peerId = (signal['peerId'] as String?)?.trim() ?? '';
    final sdp = signal['sdp'] as String?;
    final sdpType = (signal['sdpType'] as String?) ?? 'offer';
    if (peerId.isEmpty || sdp == null || sdp.isEmpty) return;

    // Close any prior transport under the same peerId before renegotiation.
    if (_peers.containsKey(peerId)) {
      await _closePeer(peerId, notifyEngine: false);
    }

    try {
      final pc = await createPeerConnection(_rtcConfig);
      final transport = _GuestPeerTransport(peerId: peerId, connection: pc);
      _peers[peerId] = transport;

      pc
        ..onIceCandidate = (candidate) {
          if (candidate.candidate == null || candidate.candidate!.isEmpty) {
            return;
          }
          unawaited(
            _signaling.publishSignal(<String, Object?>{
              's': 'ICE',
              'from': 'host',
              'to': peerId,
              'candidate': candidate.toMap(),
            }),
          );
        }
        ..onConnectionState = (state) {
          if (state == RTCPeerConnectionState.RTCPeerConnectionStateFailed ||
              state == RTCPeerConnectionState.RTCPeerConnectionStateClosed ||
              state ==
                  RTCPeerConnectionState.RTCPeerConnectionStateDisconnected) {
            unawaited(_closePeer(peerId));
          }
        }
        ..onDataChannel = (channel) {
          transport.channel = channel;
          channel
            ..onDataChannelState = (dcState) {
              if (dcState == RTCDataChannelState.RTCDataChannelClosed) {
                unawaited(_closePeer(peerId));
              }
            }
            ..onMessage = (message) {
              if (!message.isBinary) {
                _handleDataChannelText(peerId, message.text);
              }
            };
        };

      await pc.setRemoteDescription(RTCSessionDescription(sdp, sdpType));
      final answer = await pc.createAnswer();
      await pc.setLocalDescription(answer);

      await _signaling.publishSignal(<String, Object?>{
        's': 'ANSWER',
        'to': peerId,
        'sdp': answer.sdp,
        'sdpType': answer.type ?? 'answer',
      });
    } on Object {
      await _closePeer(peerId, notifyEngine: false);
    }
  }

  Future<void> _handleRemoteIce(Map<String, Object?> signal) async {
    final to = signal['to'] as String?;
    final from = signal['from'] as String?;
    if (to != 'host' || from == null) return;
    final transport = _peers[from];
    if (transport == null) return;

    final rawCand = signal['candidate'];
    if (rawCand is! Map<String, Object?>) return;
    final candidateStr = rawCand['candidate'] as String?;
    final sdpMid = rawCand['sdpMid'] as String?;
    final sdpMLineIndex = rawCand['sdpMLineIndex'] as int?;
    if (candidateStr == null || candidateStr.isEmpty) return;

    try {
      await transport.connection.addCandidate(
        RTCIceCandidate(candidateStr, sdpMid, sdpMLineIndex),
      );
    } on Object {
      // Ignore late or duplicate ICE candidates.
    }
  }

  void _handleDataChannelText(String peerId, String rawText) {
    final engine = _engine;
    if (engine == null) return;

    try {
      final decoded = jsonDecode(rawText);
      if (decoded is! Map<String, Object?>) return;

      final message = P2pProtocolMessage.parseInbound(decoded);
      final outcome = engine.handlePeerMessage(
        peerId: peerId,
        message: message,
      );

      for (final rejection in outcome.rejections) {
        _sendToPeer(peerId, rejection.toJson());
      }

      if (outcome.shouldBroadcastSync) {
        _broadcastStateSync(
          actingPeerId: peerId,
          ackedActionIds: outcome.ackedActionIds,
        );
      }

      _emitSnapshot();
    } on Object {
      // Ignore malformed peer packets safely.
    }
  }

  void _broadcastStateSync({
    String? actingPeerId,
    List<String> ackedActionIds = const [],
  }) {
    final engine = _engine;
    if (engine == null) return;

    for (final peerId in _peers.keys) {
      final sync = engine.buildStateSyncForPeer(
        peerId,
        ackedActionIds:
            peerId == actingPeerId ? ackedActionIds : const [],
      );
      _sendToPeer(peerId, sync.toJson());
    }
  }

  void _broadcastRawToAll(Map<String, Object?> json) {
    for (final peerId in _peers.keys) {
      _sendToPeer(peerId, json);
    }
  }

  void _sendToPeer(String peerId, Map<String, Object?> json) {
    final channel = _peers[peerId]?.channel;
    if (channel == null ||
        channel.state != RTCDataChannelState.RTCDataChannelOpen) {
      return;
    }
    try {
      channel.send(RTCDataChannelMessage(jsonEncode(json)));
    } on Object {
      // Broken channel will be cleaned up on close/resume.
    }
  }

  Future<void> _closePeer(
    String peerId, {
    bool notifyEngine = true,
  }) async {
    final transport = _peers.remove(peerId);
    if (transport == null) return;
    try {
      await transport.channel?.close();
    } on Object {
      // Ignore close errors.
    }
    try {
      await transport.connection.close();
    } on Object {
      // Ignore close errors.
    }

    if (notifyEngine && _engine != null) {
      final outcome = _engine!.handlePeerDisconnected(peerId);
      if (outcome.shouldBroadcastSync) {
        _broadcastStateSync();
      }
      _emitSnapshot();
    }
  }

  P2pHostSessionSnapshot _buildSnapshot({bool isReconnecting = false}) {
    return P2pHostSessionSnapshot(
      inviteLink: _activeLink!,
      bill: _engine!.currentBill,
      connectedPublicIds: _engine!.connectedGuestPublicIds,
      connectedRelayCount: _signaling.connectedRelayCount,
      isReconnecting: isReconnecting,
    );
  }

  void _emitSnapshot({bool isReconnecting = false}) {
    if (_activeLink == null ||
        _engine == null ||
        _snapshotController.isClosed) {
      return;
    }
    _snapshotController.add(_buildSnapshot(isReconnecting: isReconnecting));
  }

  Future<void> _enableWakelockSafely() async {
    try {
      await WakelockPlus.enable();
    } on Object {
      // Wakelock unsupported in headless/test environments.
    }
  }

  Future<void> _disableWakelockSafely() async {
    try {
      await WakelockPlus.disable();
    } on Object {
      // Wakelock unsupported in headless/test environments.
    }
  }
}

final class _GuestPeerTransport {
  _GuestPeerTransport({
    required this.peerId,
    required this.connection,
  });

  final String peerId;
  final RTCPeerConnection connection;
  RTCDataChannel? channel;
}
