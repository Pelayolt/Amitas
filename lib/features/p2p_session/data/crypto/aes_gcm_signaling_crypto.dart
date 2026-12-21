import 'dart:convert';
import 'dart:math';

import 'package:amitas/core/error/failure.dart';
import 'package:amitas/core/result/result.dart';
import 'package:amitas/features/p2p_session/domain/services/signaling_crypto.dart';
import 'package:cryptography/cryptography.dart';

/// Concrete [SignalingCrypto] using AES-256-GCM authenticated encryption
/// (`package:cryptography`), byte-for-byte interoperable with WebCrypto's
/// `crypto.subtle.encrypt/decrypt({ name: 'AES-GCM' })` in `/web_guest`.
///
/// Wire format: unpadded Base64URL of `nonce(12B) || ciphertext || mac(16B)`.
final class AesGcmSignalingCrypto implements SignalingCrypto {
  /// Creates an [AesGcmSignalingCrypto].
  AesGcmSignalingCrypto({
    AesGcm? cipher,
    Sha256? sha256,
    Random? secureRandom,
  })  : _cipher = cipher ?? AesGcm.with256bits(),
        _sha256 = sha256 ?? Sha256(),
        _random = secureRandom ?? Random.secure();

  static const int _nonceLength = 12;
  static const int _macLength = 16;

  final AesGcm _cipher;
  final Sha256 _sha256;
  final Random _random;

  @override
  Future<String> deriveRoomTopicHash({
    required String roomId,
    required String secretKeyBase64Url,
  }) async {
    final input = utf8.encode('amitas:topic:$roomId:$secretKeyBase64Url');
    final digest = await _sha256.hash(input);
    final hex = StringBuffer();
    for (var i = 0; i < 16; i++) {
      hex.write(digest.bytes[i].toRadixString(16).padLeft(2, '0'));
    }
    return hex.toString();
  }

  @override
  Future<Result<String, Failure>> encrypt({
    required String plaintext,
    required String secretKeyBase64Url,
    required String roomId,
  }) async {
    try {
      final keyBytes = await _resolveKeyBytes(secretKeyBase64Url);
      final secretKey = SecretKey(keyBytes);
      final nonce = List<int>.generate(
        _nonceLength,
        (_) => _random.nextInt(256),
      );
      final aad = utf8.encode('amitas:sig:$roomId');

      final secretBox = await _cipher.encrypt(
        utf8.encode(plaintext),
        secretKey: secretKey,
        nonce: nonce,
        aad: aad,
      );

      final combined = <int>[
        ...secretBox.nonce,
        ...secretBox.cipherText,
        ...secretBox.mac.bytes,
      ];
      return Success(base64UrlEncode(combined).replaceAll('=', ''));
    } on Object catch (error) {
      return Err(
        P2pFailure(
          message: 'Error al cifrar el mensaje de señalización P2P.',
          code: 'signaling_encrypt_failed',
          cause: error,
        ),
      );
    }
  }

  @override
  Future<Result<String, Failure>> decrypt({
    required String ciphertextBase64Url,
    required String secretKeyBase64Url,
    required String roomId,
  }) async {
    try {
      final combined = base64Url.decode(
        base64Url.normalize(ciphertextBase64Url.trim()),
      );
      if (combined.length < _nonceLength + _macLength) {
        return const Err(
          P2pFailure(
            message: 'Mensaje de señalización cifrado truncado.',
            code: 'signaling_ciphertext_too_short',
          ),
        );
      }

      final nonce = combined.sublist(0, _nonceLength);
      final macBytes = combined.sublist(combined.length - _macLength);
      final cipherText = combined.sublist(
        _nonceLength,
        combined.length - _macLength,
      );

      final keyBytes = await _resolveKeyBytes(secretKeyBase64Url);
      final secretKey = SecretKey(keyBytes);
      final aad = utf8.encode('amitas:sig:$roomId');

      final clearBytes = await _cipher.decrypt(
        SecretBox(cipherText, nonce: nonce, mac: Mac(macBytes)),
        secretKey: secretKey,
        aad: aad,
      );
      return Success(utf8.decode(clearBytes));
    } on SecretBoxAuthenticationError catch (error) {
      return Err(
        P2pFailure(
          message: 'Clave o firma de señalización inválida.',
          code: 'signaling_auth_failed',
          cause: error,
        ),
      );
    } on Object catch (error) {
      return Err(
        P2pFailure(
          message: 'Error al descifrar la señalización P2P.',
          code: 'signaling_decrypt_failed',
          cause: error,
        ),
      );
    }
  }

  Future<List<int>> _resolveKeyBytes(String secretKeyBase64Url) async {
    try {
      final decoded = base64Url.decode(
        base64Url.normalize(secretKeyBase64Url.trim()),
      );
      if (decoded.length == 32) return decoded;
    } on FormatException {
      // Fall back to SHA-256 derivation for non-32B custom keys.
    }
    final digest = await _sha256.hash(utf8.encode(secretKeyBase64Url.trim()));
    return digest.bytes;
  }
}
