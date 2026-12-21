import 'dart:async';
import 'dart:convert';

import 'package:amitas/core/error/failure.dart';
import 'package:amitas/core/result/result.dart';
import 'package:amitas/features/p2p_session/data/crypto/nostr_bip340_signer.dart';
import 'package:amitas/features/p2p_session/domain/services/signaling_crypto.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

/// Ephemeral multi-relay WebSocket signaling client over public Nostr relays
/// (NIP-01 ephemeral kind `24071`) with AES-256-GCM end-to-end encryption.
///
/// Connects in parallel to 3 free public relays, deduplicates events by Nostr
/// `id`, and disconnects cleanly when the collaborative session stops.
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
        _channelFactory = channelFactory ?? WebSocketChannel.connect;

  /// Default free public Nostr relays supporting NIP-01 ephemeral events.
  static const List<String> defaultRelayUrls = [
    'wss://relay.damus.io',
    'wss://nos.lol',
    'wss://relay.primal.net',
  ];

  final SignalingCrypto _crypto;
  final NostrBip340Signer _signer;
  final List<String> _relayUrls;
  final WebSocketChannel Function(Uri uri) _channelFactory;

  final StreamController<Map<String, Object?>> _incomingController =
      StreamController<Map<String, Object?>>.broadcast();
  final StreamController<int> _connectedCountController =
      StreamController<int>.broadcast();

  final Map<String, WebSocketChannel> _channels = {};
  final List<StreamSubscription<dynamic>> _subscriptions = [];
  final Set<String> _seenEventIds = {};

  String? _roomId;
  String? _secretKey;
  String? _roomTopicHash;
  String? _privateKeyHex;
  String? _publicKeyHex;
  String? _subscriptionId;

  /// Stream of authenticated, decrypted JSON signaling payloads from peers.
  Stream<Map<String, Object?>> get incomingSignals =>
      _incomingController.stream;

  /// Stream emitting the live count of connected Nostr relays.
  Stream<int> get connectedRelayCountStream => _connectedCountController.stream;

  /// Current count of active relay sockets.
  int get connectedRelayCount => _channels.length;

  /// Opens WebSocket connections to the configured relays and subscribes to
  /// ephemeral room events tagged with the opaque derived topic hash.
  Future<void> connect({
    required String roomId,
    required String secretKeyBase64Url,
  }) async {
    await disconnect();

    _roomId = roomId;
    _secretKey = secretKeyBase64Url;
    _privateKeyHex ??= _signer.generatePrivateKeyHex();
    _publicKeyHex = _signer.derivePublicKeyHex(_privateKeyHex!);
    _roomTopicHash = await _crypto.deriveRoomTopicHash(
      roomId: roomId,
      secretKeyBase64Url: secretKeyBase64Url,
    );
    _subscriptionId = 'amitas_${_roomTopicHash!.substring(0, 8)}';

    final sinceSeconds =
        (DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000) - 30;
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
      try {
        final channel = _channelFactory(Uri.parse(url));
        _channels[url] = channel;
        _notifyRelayCount();

        final sub = channel.stream.listen(
          _handleRelayFrame,
          onError: (_) => _dropRelay(url),
          onDone: () => _dropRelay(url),
        );
        _subscriptions.add(sub);

        channel.sink.add(reqPayload);
      } on Object {
        _dropRelay(url);
      }
    }
  }

  /// Encrypts [signalPayload] with AES-256-GCM, signs it as a NIP-01 ephemeral
  /// event (kind `24071`), and publishes it across all connected relays.
  Future<void> publishSignal(Map<String, Object?> signalPayload) async {
    final roomId = _roomId;
    final secretKey = _secretKey;
    final topicHash = _roomTopicHash;
    final privateKey = _privateKeyHex;
    if (roomId == null ||
        secretKey == null ||
        topicHash == null ||
        privateKey == null ||
        _channels.isEmpty) {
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
    for (final entry in _channels.entries.toList()) {
      try {
        entry.value.sink.add(frame);
      } on Object {
        _dropRelay(entry.key);
      }
    }
  }

  /// Disconnects from all Nostr relays and clears active subscriptions.
  Future<void> disconnect() async {
    final subId = _subscriptionId;
    for (final channel in _channels.values) {
      try {
        if (subId != null) {
          channel.sink.add(jsonEncode(['CLOSE', subId]));
        }
        await channel.sink.close();
      } on Object {
        // Ignore already-closed relay sockets.
      }
    }
    _channels.clear();
    for (final sub in _subscriptions) {
      await sub.cancel();
    }
    _subscriptions.clear();
    _notifyRelayCount();
  }

  /// Permanently closes all streams and sockets.
  Future<void> dispose() async {
    await disconnect();
    await _incomingController.close();
    await _connectedCountController.close();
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

  void _dropRelay(String url) {
    if (_channels.remove(url) != null) {
      _notifyRelayCount();
    }
  }

  void _notifyRelayCount() {
    if (!_connectedCountController.isClosed) {
      _connectedCountController.add(_channels.length);
    }
  }
}
