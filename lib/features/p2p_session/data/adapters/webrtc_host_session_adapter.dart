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
/// Resilience features:
/// - Application-level `PING`/`PONG` heartbeat every 4 s to detect zombie
///   channels after OS background suspension without waiting for SCTP timeouts.
/// - Buffers early trickle ICE candidates received before
///   `setRemoteDescription`.
/// - On `resumeHosting()`, reopens Nostr relays (awaiting real readiness),
///   probes existing channels (evicting zombies), and emits staged
///   `HOST_RESUMED` beacons (`0s`, `+2s`, `+5s`) so waiting guests reconnect
///   immediately and drain `pendingActions`.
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

  static const Duration _heartbeatInterval = Duration(seconds: 4);
  static const Duration _zombieTimeout = Duration(seconds: 11);

  final NostrRelaySignalingClient _signaling;
  final StreamController<P2pHostSessionSnapshot> _snapshotController =
      StreamController<P2pHostSessionSnapshot>.broadcast();

  final Map<String, _GuestPeerTransport> _peers = {};
  final Map<String, List<RTCIceCandidate>> _earlyIceByPeerId = {};
  final List<Timer> _resumeBeaconTimers = [];

  HostProtocolEngine? _engine;
  GuestInviteLink? _activeLink;
  StreamSubscription<Map<String, Object?>>? _signalSub;
  StreamSubscription<int>? _relayCountSub;
  Timer? _heartbeatTimer;
  int _resumeEpoch = 0;
  int _sessionEpoch = 0;

  @override
  Stream<P2pHostSessionSnapshot> get snapshots => _snapshotController.stream;

  @override
  Future<Result<P2pHostSessionSnapshot, Failure>> startHosting({
    required GuestInviteLink inviteLink,
    required Bill initialBill,
  }) async {
    try {
      await stopHosting();
      final epoch = ++_sessionEpoch;

      _activeLink = inviteLink;
      _engine = HostProtocolEngine(initialBill: initialBill);

      await _enableWakelockSafely();
      if (epoch != _sessionEpoch) {
        await _disableWakelockSafely();
        return const Err(
          P2pFailure(
            message: 'Sesión P2P cerrada antes de completarse.',
            code: 'p2p_host_cancelled',
          ),
        );
      }

      _signalSub = _signaling.incomingSignals.listen(_handleIncomingSignal);
      _relayCountSub = _signaling.connectedRelayCountStream.listen(
        (_) => _emitSnapshot(),
      );

      await _signaling.connect(
        roomId: inviteLink.roomId,
        secretKeyBase64Url: inviteLink.secretKey,
      );
      if (epoch != _sessionEpoch) {
        await _signaling.disconnect();
        return const Err(
          P2pFailure(
            message: 'Sesión P2P cerrada antes de completarse.',
            code: 'p2p_host_cancelled',
          ),
        );
      }

      _startHeartbeat();

      // Emit an initial wake beacon in case a guest opened the QR/link a
      // moment before the Host completed its first relay handshake.
      _resumeEpoch += 1;
      unawaited(_publishHostResumed(_resumeEpoch));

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
      _cancelResumeBeacons();
      await _enableWakelockSafely();

      // Re-open Nostr signaling sockets and wait until at least 1 relay is
      // ready before emitting HOST_RESUMED beacons.
      await _signaling.connect(
        roomId: link.roomId,
        secretKeyBase64Url: link.secretKey,
      );

      // Tear down clearly closed channels and immediately PING remaining ones
      // so half-open zombie sockets from OS suspension are evicted fast.
      final probeTime = DateTime.now();
      for (final entry in _peers.entries.toList()) {
        final transport = entry.value;
        if (!transport.isChannelOpen) {
          await _closePeer(entry.key);
        } else {
          transport.lastActivityAt = probeTime.subtract(
            const Duration(seconds: 8),
          );
          _sendToPeer(entry.key, <String, Object?>{
            'type': 'PING',
            'ts': probeTime.millisecondsSinceEpoch,
          });
        }
      }

      // Broadcast staged HOST_RESUMED beacons (0s, +2s, +5s) so guests whose
      // browsers were reconnecting to relays never miss the wake-up signal.
      _resumeEpoch += 1;
      final epoch = _resumeEpoch;
      await _publishHostResumed(epoch);
      _resumeBeaconTimers
        ..add(
          Timer(
            const Duration(seconds: 2),
            () => unawaited(_publishHostResumed(epoch)),
          ),
        )
        ..add(
          Timer(
            const Duration(seconds: 5),
            () => unawaited(_publishHostResumed(epoch)),
          ),
        );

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
    final stopEpoch = ++_sessionEpoch;
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
    _cancelResumeBeacons();

    final signalCancel = _signalSub?.cancel();
    _signalSub = null;
    final relayCountCancel = _relayCountSub?.cancel();
    _relayCountSub = null;
    _engine = null;
    _activeLink = null;
    _earlyIceByPeerId.clear();

    final peerIds = _peers.keys.toList(growable: false);
    await Future.wait([
      if (signalCancel != null) signalCancel.catchError((Object _) {}),
      if (relayCountCancel != null) relayCountCancel.catchError((Object _) {}),
      for (final peerId in peerIds) _closePeer(peerId, notifyEngine: false),
      _signaling.disconnect(),
    ]);
    _peers.clear();

    if (stopEpoch == _sessionEpoch) {
      await _disableWakelockSafely();
    }
  }

  void _startHeartbeat() {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = Timer.periodic(_heartbeatInterval, (_) {
      final now = DateTime.now();
      for (final entry in _peers.entries.toList()) {
        final transport = entry.value;
        if (!transport.isChannelOpen) continue;
        if (now.difference(transport.lastActivityAt) > _zombieTimeout) {
          unawaited(_closePeer(entry.key));
          continue;
        }
        _sendToPeer(entry.key, <String, Object?>{
          'type': 'PING',
          'ts': now.millisecondsSinceEpoch,
        });
      }
    });
  }

  Future<void> _publishHostResumed(int epoch) async {
    if (_activeLink == null || _engine == null) return;
    await _signaling.publishSignal(<String, Object?>{
      's': 'HOST_RESUMED',
      'epoch': epoch,
    });
  }

  void _cancelResumeBeacons() {
    for (final timer in _resumeBeaconTimers) {
      timer.cancel();
    }
    _resumeBeaconTimers.clear();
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

    if (_peers.containsKey(peerId)) {
      await _closePeer(peerId, notifyEngine: false);
    }

    try {
      final pc = await createPeerConnection(_rtcConfig);
      if (_engine == null || _activeLink == null) {
        unawaited(
          pc.close().timeout(const Duration(milliseconds: 400)).catchError(
                (Object _) {},
              ),
        );
        return;
      }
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
              state == RTCPeerConnectionState.RTCPeerConnectionStateClosed) {
            unawaited(_closePeer(peerId));
          }
        }
        ..onIceConnectionState = (state) {
          if (state == RTCIceConnectionState.RTCIceConnectionStateFailed ||
              state == RTCIceConnectionState.RTCIceConnectionStateClosed) {
            unawaited(_closePeer(peerId));
          }
        }
        ..onDataChannel = (channel) {
          transport
            ..channel = channel
            ..isChannelOpen =
                channel.state == RTCDataChannelState.RTCDataChannelOpen
            ..lastActivityAt = DateTime.now();
          channel
            ..onDataChannelState = (dcState) {
              if (dcState == RTCDataChannelState.RTCDataChannelOpen) {
                transport
                  ..isChannelOpen = true
                  ..lastActivityAt = DateTime.now();
              } else if (dcState == RTCDataChannelState.RTCDataChannelClosed ||
                  dcState == RTCDataChannelState.RTCDataChannelClosing) {
                transport.isChannelOpen = false;
                unawaited(_closePeer(peerId));
              }
            }
            ..onMessage = (message) {
              transport
                ..isChannelOpen = true
                ..lastActivityAt = DateTime.now();
              if (!message.isBinary) {
                _handleDataChannelText(peerId, message.text);
              }
            };
        };

      await pc.setRemoteDescription(RTCSessionDescription(sdp, sdpType));
      transport.remoteDescriptionSet = true;

      // Flush any early ICE candidates that arrived before OFFER or while
      // `createPeerConnection` was initializing.
      final preOfferCandidates = _earlyIceByPeerId.remove(peerId) ?? const [];
      for (final candidate in [
        ...preOfferCandidates,
        ...transport.pendingIceCandidates,
      ]) {
        try {
          await pc.addCandidate(candidate);
        } on Object {
          // Ignore invalid early candidate.
        }
      }
      transport.pendingIceCandidates.clear();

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

    final rawCand = signal['candidate'];
    if (rawCand is! Map<String, Object?>) return;
    final candidateStr = rawCand['candidate'] as String?;
    final sdpMid = rawCand['sdpMid'] as String?;
    final sdpMLineIndex = (rawCand['sdpMLineIndex'] as num?)?.toInt();
    if (candidateStr == null || candidateStr.isEmpty) return;

    final candidate = RTCIceCandidate(candidateStr, sdpMid, sdpMLineIndex);
    final transport = _peers[from];
    if (transport == null) {
      // Buffer ICE candidates that arrive before OFFER finishes decrypting or
      // while native `createPeerConnection` is still initializing.
      final queue = _earlyIceByPeerId.putIfAbsent(from, () => []);
      if (queue.length < 40) {
        queue.add(candidate);
      }
      return;
    }

    if (!transport.remoteDescriptionSet) {
      transport.pendingIceCandidates.add(candidate);
      return;
    }

    try {
      await transport.connection.addCandidate(candidate);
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

      final type = decoded['type'] as String?;
      if (type == 'PING') {
        _sendToPeer(peerId, <String, Object?>{
          'type': 'PONG',
          'ts': decoded['ts'],
        });
        return;
      }
      if (type == 'PONG') {
        // Activity timestamp already refreshed on message arrival.
        return;
      }

      final message = P2pProtocolMessage.parseInbound(decoded);
      final outcome = engine.handlePeerMessage(
        peerId: peerId,
        message: message,
      );

      // Clean up superseded zombie transport immediately on guest reconnect.
      if (outcome.replacedPeerId != null) {
        unawaited(_closePeer(outcome.replacedPeerId!, notifyEngine: false));
      }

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
        ackedActionIds: peerId == actingPeerId ? ackedActionIds : const [],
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
    final transport = _peers[peerId];
    final channel = transport?.channel;
    if (transport == null || channel == null || !transport.isChannelOpen) {
      return;
    }
    try {
      channel.send(RTCDataChannelMessage(jsonEncode(json)));
    } on Object {
      transport.isChannelOpen = false;
      unawaited(_closePeer(peerId));
    }
  }

  Future<void> _closePeer(
    String peerId, {
    bool notifyEngine = true,
  }) async {
    _earlyIceByPeerId.remove(peerId);
    final transport = _peers.remove(peerId);
    if (transport == null) return;
    transport.isChannelOpen = false;
    try {
      await transport.channel
          ?.close()
          .timeout(const Duration(milliseconds: 400));
    } on Object {
      // Ignore close errors or timeouts.
    }
    try {
      await transport.connection
          .close()
          .timeout(const Duration(milliseconds: 400));
    } on Object {
      // Ignore close errors or timeouts.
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
  }) : lastActivityAt = DateTime.now();

  final String peerId;
  final RTCPeerConnection connection;
  final List<RTCIceCandidate> pendingIceCandidates = [];
  RTCDataChannel? channel;
  bool isChannelOpen = false;
  bool remoteDescriptionSet = false;
  DateTime lastActivityAt;
}
