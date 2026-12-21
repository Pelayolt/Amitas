import 'package:amitas/core/error/failure.dart';
import 'package:amitas/core/result/result.dart';

/// Cryptographic service contract for end-to-end encrypted ephemeral signaling
/// over public Nostr relays using the room's 256-bit URL `#key=`.
abstract interface class SignalingCrypto {
  /// Derives an opaque, non-correlatable public Nostr `#t` topic tag from
  /// [roomId] and [secretKeyBase64Url] so relay observers cannot scrape rooms.
  Future<String> deriveRoomTopicHash({
    required String roomId,
    required String secretKeyBase64Url,
  });

  /// Encrypts a UTF-8 JSON signaling payload with authenticated encryption
  /// (AES-256-GCM) bound to [roomId] as AAD, returning unpadded Base64URL.
  Future<Result<String, Failure>> encrypt({
    required String plaintext,
    required String secretKeyBase64Url,
    required String roomId,
  });

  /// Authenticates and decrypts a Base64URL signaling ciphertext bound to
  /// [roomId] as AAD.
  Future<Result<String, Failure>> decrypt({
    required String ciphertextBase64Url,
    required String secretKeyBase64Url,
    required String roomId,
  });
}
