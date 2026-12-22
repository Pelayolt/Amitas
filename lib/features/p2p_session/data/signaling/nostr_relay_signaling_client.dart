import 'dart:async';
import 'dart:convert';

import 'package:amitas/core/error/failure.dart';
import 'package:amitas/core/result/result.dart';
import 'package:amitas/features/p2p_session/data/crypto/nostr_bip340_signer.dart';
import 'package:amitas/features/p2p_session/domain/services/signaling_crypto.dart';
import 'package:web_socket_channel/io.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

/// Ephemeral multi-relay WebSocket signaling client over public Nostr relays
/// (NIP-01 ephemeral kind `24071`) with AES-256-GCM end-to-end encryption.
///
/// Awaits real WebSocket `ready` handshakes per relay, buffers recent outbound
/// signaling frames for 10 seconds so slower-opening relays receive them too,
/// and deduplicates inbound events by Nostr `id`.
final class NostrRelaySignalingClient {
  /// Creates a [NostrRelaySignalingClient].
  NostrRelaySignalingClient({
    required SignalingCrypto crypto,
    NostrBip340Signer? signer,
    List<String> relayUrls = defaultRelayUrls,
    WebSocketChannel Function(Uri uri)? channelFactory,
  })  : _crypto = crypto,
        _signer = signer ?? NostrBip340Signer(),
        _relayUrls = List<String>.unmodifiable(relayUrls),
        _channelFactory = channelFactory ?? _defaultChannelFactory;

  static WebSocketChannel _defaultChannelFactory(Uri uri) =>
      IOWebSocketChannel.connect(
        uri,
        pingInterval: const Duration(seconds: 8),
      );

  /// Default free public Nostr relays verified for fast NIP-01 ephemeral
  /// (`kind: 24071`) delivery.
  static const List<String> defaultRelayUrls = [
    'wss://nostr.mom',
    'wss://nos.lol',
    'wss://relay.primal.net',
    'wss://relay.snort.social',
  ];

  static const Duration _outboxTtl = Duration(seconds: 10);

  final SignalingCrypto _crypto;
  final NostrBip340Signer _signer;
  final List<String> _relayUrls;
  final WebSocketChannel Function(Uri uri) _channelFactory;

  final StreamController<Map<String, Object?>> _incomingController =
      StreamController<Map<String, Object?>>.broadcast();
  final StreamController<int> _connectedCountController =
      StreamController<int>.broadcast();

  final Map<String, WebSocketChannel> _readyChannels = {};
  final Map<String, WebSocketChannel> _allChannels = {};
  final List<StreamSubscription<dynamic>> _subscriptions = [];
  final Set<String> _seenEventIds = {};
  final List<_QueuedFrame> _recentOutbox = [];

  Completer<void>? _anyRelayReadyCompleter;
  String? _roomId;
  String? _secretKey;
  String? _roomTopicHash;
  String? _privateKeyHex;
  String? _publicKeyHex;
  String? _subscriptionId;
  int _connectGeneration = 0;

  /// Stream of authenticated, decrypted JSON signaling payloads from peers.
  Stream<Map<String, Object?>> get incomingSignals =>
      _incomingController.stream;

  /// Stream emitting the live count of ready Nostr relays.
  Stream<int> get connectedRelayCountStream => _connectedCountController.stream;

  /// Current count of ready relay sockets.
  int get connectedRelayCount => _readyChannels.length;

  /// Opens WebSocket connections to the configured relays, waits until at least
  /// one relay completes its WebSocket handshake (up to [readyTimeout]), and
  /// subscribes to ephemeral room events tagged with the opaque topic hash.
  Future<void> connect({
    required String roomId,
    required String secretKeyBase64Url,
    Duration readyTimeout = const Duration(milliseconds: 2500),
  }) async {
    await disconnect();

    _connectGeneration += 1;
    final generation = _connectGeneration;
    _roomId = roomId;
    _secretKey = secretKeyBase64Url;
    _privateKeyHex ??= _signer.generatePrivateKeyHex();
    _publicKeyHex = _signer.derivePublicKeyHex(_privateKeyHex!);
    _roomTopicHash = await _crypto.deriveRoomTopicHash(
      roomId: roomId,
      secretKeyBase64Url: secretKeyBase64Url,
    );
    _subscriptionId = 'amitas_${_roomTopicHash!.substring(0, 8)}';
    _anyRelayReadyCompleter = Completer<void>();

    final sinceSeconds =
        (DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000) - 45;
    final reqPayload = jsonEncode([
      'REQ',
      _subscriptionId,
      <String, Object?>{
        'kinds': [NostrBip340Signer.ephemeralSignalingKind],
        '#t': [_roomTopicHash],
        'since': sinceSeconds,
      },
    ]);

    for (final url in _relayUrls) {
      unawaited(
        _connectSingleRelay(
          url: url,
          reqPayload: reqPayload,
          generation: generation,
        ),
      );
    }

    // Wait briefly until at least one relay socket is genuinely open before
    // returning so subsequent `publishSignal` calls actually hit the wire.
    try {
      await _anyRelayReadyCompleter!.future.timeout(readyTimeout);
    } on TimeoutException {
      // Relays continue connecting asynchronously in background.
    }
  }

  /// Encrypts [signalPayload] with AES-256-GCM, signs it as a NIP-01 ephemeral
  /// event (kind `24071`), and publishes it across all ready relays (buffering
  /// briefly for relays still completing their handshake).
  Future<void> publishSignal(Map<String, Object?> signalPayload) async {
    final roomId = _roomId;
    final secretKey = _secretKey;
    final topicHash = _roomTopicHash;
    final privateKey = _privateKeyHex;
    if (roomId == null ||
        secretKey == null ||
        topicHash == null ||
        privateKey == null) {
      return;
    }

    final encryptedResult = await _crypto.encrypt(
      plaintext: jsonEncode(signalPayload),
      secretKeyBase64Url: secretKey,
      roomId: roomId,
    );
    if (encryptedResult is! Success<String, Failure>) return;

    final event = await _signer.buildSignedEvent(
      privateKeyHex: privateKey,
      roomTopicHash: topicHash,
      encryptedContent: encryptedResult.value,
    );
    final eventId = event['id']! as String;
    _seenEventIds.add(eventId);

    final frame = jsonEncode(['EVENT', event]);
    _pruneOutbox();
    _recentOutbox.add(_QueuedFrame(frame: frame, createdAt: DateTime.now()));
    if (_recentOutbox.length > 25) {
      _recentOutbox.removeAt(0);
    }

    for (final entry in _readyChannels.entries.toList()) {
      try {
        entry.value.sink.add(frame);
      } on Object {
        _dropRelay(entry.key, channel: entry.value);
      }
    }
  }

  /// Disconnects from all Nostr relays and clears active subscriptions.
  ///
  /// Detaches local collections and notifies `connectedRelayCount == 0`
  /// immediately before closing sockets in parallel with a bounded timeout so
  /// an unresponsive relay or `onDone` callback can never hang teardown or
  /// trigger a `ConcurrentModificationError`.
  Future<void> disconnect() async {
    _connectGeneration += 1;
    final subId = _subscriptionId;

    final channelsToClose = _allChannels.values.toList(growable: false);
    final subsToCancel = List<StreamSubscription<dynamic>>.of(_subscriptions);
    _readyChannels.clear();
    _allChannels.clear();
    _subscriptions.clear();
    _recentOutbox.clear();
    _roomId = null;
    _secretKey = null;
    _roomTopicHash = null;
    _subscriptionId = null;

    if (_anyRelayReadyCompleter != null &&
        !_anyRelayReadyCompleter!.isCompleted) {
      _anyRelayReadyCompleter!.complete();
    }
    _anyRelayReadyCompleter = null;
    _notifyRelayCount();

    await Future.wait([
      for (final sub in subsToCancel)
        sub.cancel().catchError((Object _) {}),
      for (final channel in channelsToClose)
        _closeChannelSafely(channel, subId: subId),
    ]);
  }

  /// Permanently closes all streams and sockets.
  Future<void> dispose() async {
    await disconnect();
    await _incomingController.close();
    await _connectedCountController.close();
  }

  Future<void> _closeChannelSafely(
    WebSocketChannel channel, {
    required String? subId,
  }) async {
    try {
      if (subId != null) {
        channel.sink.add(jsonEncode(['CLOSE', subId]));
      }
    } on Object {
      // Ignore send errors on closed or unready relay sockets.
    }
    try {
      await channel.sink.close().timeout(const Duration(milliseconds: 400));
    } on Object {
      // Never block indefinitely waiting for a remote WebSocket close ACK.
    }
  }

  Future<void> _connectSingleRelay({
    required String url,
    required String reqPayload,
    required int generation,
  }) async {
    WebSocketChannel? channel;
    try {
      channel = _channelFactory(Uri.parse(url));
      if (generation != _connectGeneration) {
        unawaited(_closeChannelSafely(channel, subId: null));
        return;
      }
      _allChannels[url] = channel;

      await channel.ready.timeout(const Duration(seconds: 6));
      if (generation != _connectGeneration) {
        _dropRelay(url, channel: channel);
        unawaited(_closeChannelSafely(channel, subId: null));
        return;
      }

      _readyChannels[url] = channel;
      if (_anyRelayReadyCompleter != null &&
          !_anyRelayReadyCompleter!.isCompleted) {
        _anyRelayReadyCompleter!.complete();
      }
      _notifyRelayCount();

      final boundChannel = channel;
      final sub = boundChannel.stream.listen(
        _handleRelayFrame,
        onError: (_) => _dropRelay(url, channel: boundChannel),
        onDone: () => _dropRelay(url, channel: boundChannel),
      );
      _subscriptions.add(sub);

      boundChannel.sink.add(reqPayload);

      // Replay any recent signaling frames (e.g. HOST_RESUMED / ANSWER) onto
      // this newly opened relay so late-connecting relays stay in sync.
      _pruneOutbox();
      for (final queued in List<_QueuedFrame>.of(_recentOutbox)) {
        boundChannel.sink.add(queued.frame);
      }
    } on Object {
      _dropRelay(url, channel: channel);
    }
  }

  Future<void> _handleRelayFrame(dynamic raw) async {
    if (raw is! String) return;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List<Object?> || decoded.length < 3) return;
      if (decoded[0] != 'EVENT') return;
      final event = decoded[2];
      if (event is! Map<String, Object?>) return;

      final eventId = event['id'] as String?;
      final pubkey = event['pubkey'] as String?;
      final content = event['content'] as String?;
      if (eventId == null || content == null) return;
      if (pubkey == _publicKeyHex) return; // Ignore own echo.
      if (!_seenEventIds.add(eventId)) return; // Deduplicate across relays.

      final roomId = _roomId;
      final secretKey = _secretKey;
      if (roomId == null || secretKey == null) return;

      final decrypted = await _crypto.decrypt(
        ciphertextBase64Url: content,
        secretKeyBase64Url: secretKey,
        roomId: roomId,
      );
      if (decrypted case Success(:final value)) {
        final signal = jsonDecode(value);
        if (signal is Map<String, Object?> && !_incomingController.isClosed) {
          _incomingController.add(signal);
        }
      }
    } on Object {
      // Drop malformed or unauthenticated frames silently.
    }
  }

  void _pruneOutbox() {
    final cutoff = DateTime.now().subtract(_outboxTtl);
    _recentOutbox.removeWhere((item) => item.createdAt.isBefore(cutoff));
  }

  void _dropRelay(String url, {WebSocketChannel? channel}) {
    if (channel != null && !identical(_allChannels[url], channel)) {
      return;
    }
    final removedReady = _readyChannels.remove(url) != null;
    _allChannels.remove(url);
    if (removedReady) {
      _notifyRelayCount();
    }
  }

  void _notifyRelayCount() {
    if (!_connectedCountController.isClosed) {
      _connectedCountController.add(_readyChannels.length);
    }
  }
}

final class _QueuedFrame {
  const _QueuedFrame({required this.frame, required this.createdAt});

  final String frame;
  final DateTime createdAt;
}
