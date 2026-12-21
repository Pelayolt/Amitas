import 'dart:convert';
import 'dart:math';

import 'package:cryptography/cryptography.dart';

/// Pure Dart secp256k1 + BIP-340 Schnorr signer & verifier for NIP-01 Nostr
/// ephemeral signaling events (kind `24071`).
///
/// Generates valid, relay-verifiable Nostr events accepted by public relays
/// (`wss://relay.damus.io`, `wss://nos.lol`, `wss://relay.primal.net`) without
/// requiring native C crypto libraries.
final class NostrBip340Signer {
  /// Creates a [NostrBip340Signer] with an optional deterministic [Sha256]
  /// or [Random] source for testing.
  NostrBip340Signer({
    Sha256? sha256,
    Random? secureRandom,
  })  : _sha256 = sha256 ?? Sha256(),
        _random = secureRandom ?? Random.secure();

  /// NIP-01 ephemeral kind used for A Mitas WebRTC signaling (20000..29999).
  static const int ephemeralSignalingKind = 24071;

  static final BigInt _p = BigInt.parse(
    'FFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFEFFFFFC2F',
    radix: 16,
  );
  static final BigInt _n = BigInt.parse(
    'FFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFEBAAEDCE6AF48A03BBFD25E8CD0364141',
    radix: 16,
  );
  static final BigInt _gx = BigInt.parse(
    '79BE667EF9DCBBAC55A06295CE870B07029BFCDB2DCE28D959F2815B16F81798',
    radix: 16,
  );
  static final BigInt _gy = BigInt.parse(
    '483ADA7726A3C4655DA4FBFC0E1108A8FD17B448A68554199C47D08FFB10D4B8',
    radix: 16,
  );
  static final BigInt _pPlusOneDiv4 = (_p + BigInt.one) >> 2;
  static final _EcPoint _g = _EcPoint(_gx, _gy);

  final Sha256 _sha256;
  final Random _random;

  /// Generates a fresh ephemeral 32-byte private key (64 lowercase hex chars).
  String generatePrivateKeyHex() {
    while (true) {
      final bytes = List<int>.generate(32, (_) => _random.nextInt(256));
      final d = _bytesToBigInt(bytes);
      if (d > BigInt.zero && d < _n) {
        return _bytesToHex(bytes);
      }
    }
  }

  /// Derives the 32-byte x-only public key (64 lowercase hex chars) from
  /// [privateKeyHex].
  String derivePublicKeyHex(String privateKeyHex) {
    final d = BigInt.parse(privateKeyHex, radix: 16);
    final point = _scalarMult(d, _g);
    return _bytesToHex(_bigIntTo32Bytes(point.x));
  }

  /// Builds and signs a complete NIP-01 Nostr ephemeral event ready to send
  /// inside `["EVENT", event]`.
  Future<Map<String, Object?>> buildSignedEvent({
    required String privateKeyHex,
    required String roomTopicHash,
    required String encryptedContent,
    int kind = ephemeralSignalingKind,
    int? createdAtSeconds,
  }) async {
    final pubkey = derivePublicKeyHex(privateKeyHex);
    final createdAt = createdAtSeconds ??
        (DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000);
    final tags = <List<String>>[
      ['t', roomTopicHash],
    ];

    final serialized = jsonEncode([
      0,
      pubkey,
      createdAt,
      kind,
      tags,
      encryptedContent,
    ]);
    final idDigest = await _sha256.hash(utf8.encode(serialized));
    final idHex = _bytesToHex(idDigest.bytes);

    final sigHex = await signSchnorrHex(
      message32Bytes: idDigest.bytes,
      privateKeyHex: privateKeyHex,
    );

    return <String, Object?>{
      'id': idHex,
      'pubkey': pubkey,
      'created_at': createdAt,
      'kind': kind,
      'tags': tags,
      'content': encryptedContent,
      'sig': sigHex,
    };
  }

  /// Signs a 32-byte digest with BIP-340 Schnorr using [privateKeyHex] and
  /// optional 32-byte [auxRand] (defaults to cryptographically secure random).
  Future<String> signSchnorrHex({
    required List<int> message32Bytes,
    required String privateKeyHex,
    List<int>? auxRand,
  }) async {
    final dPrime = BigInt.parse(privateKeyHex, radix: 16);
    if (dPrime <= BigInt.zero || dPrime >= _n) {
      throw ArgumentError('Private key scalar out of secp256k1 range.');
    }
    final pPoint = _scalarMult(dPrime, _g);
    final d = pPoint.y.isEven ? dPrime : (_n - dPrime);
    final dBytes = _bigIntTo32Bytes(d);
    final pxBytes = _bigIntTo32Bytes(pPoint.x);

    final aux = auxRand ?? List<int>.generate(32, (_) => _random.nextInt(256));
    final auxHash = await _taggedHash('BIP0340/aux', aux);
    final t = List<int>.generate(32, (i) => dBytes[i] ^ auxHash[i]);

    final rand = await _taggedHash('BIP0340/nonce', [
      ...t,
      ...pxBytes,
      ...message32Bytes,
    ]);
    final kPrime = _bytesToBigInt(rand) % _n;
    if (kPrime == BigInt.zero) {
      throw StateError('Derived zero Schnorr nonce.');
    }

    final rPoint = _scalarMult(kPrime, _g);
    final k = rPoint.y.isEven ? kPrime : (_n - kPrime);
    final rxBytes = _bigIntTo32Bytes(rPoint.x);

    final eHash = await _taggedHash('BIP0340/challenge', [
      ...rxBytes,
      ...pxBytes,
      ...message32Bytes,
    ]);
    final e = _bytesToBigInt(eHash) % _n;
    final s = (k + (e * d)) % _n;

    return _bytesToHex([...rxBytes, ..._bigIntTo32Bytes(s)]);
  }

  /// Verifies a 64-byte BIP-340 Schnorr signature [signatureHex] over
  /// [message32Bytes] against 32-byte x-only [publicKeyHex].
  Future<bool> verifySchnorrHex({
    required List<int> message32Bytes,
    required String publicKeyHex,
    required String signatureHex,
  }) async {
    try {
      if (publicKeyHex.length != 64 || signatureHex.length != 128) {
        return false;
      }
      final px = BigInt.parse(publicKeyHex, radix: 16);
      final pPoint = _liftX(px);
      if (pPoint == null) return false;

      final sigBytes = _hexToBytes(signatureHex);
      final r = _bytesToBigInt(sigBytes.sublist(0, 32));
      final s = _bytesToBigInt(sigBytes.sublist(32, 64));
      if (r >= _p || s >= _n) return false;

      final eHash = await _taggedHash('BIP0340/challenge', [
        ...sigBytes.sublist(0, 32),
        ..._bigIntTo32Bytes(px),
        ...message32Bytes,
      ]);
      final e = _bytesToBigInt(eHash) % _n;

      final sG = _scalarMult(s, _g);
      final negEP = _scalarMult((_n - e) % _n, pPoint);
      final rPoint = _pointAdd(sG, negEP);

      if (rPoint == null || !rPoint.y.isEven) return false;
      return rPoint.x == r;
    } on Object {
      return false;
    }
  }

  Future<List<int>> _taggedHash(String tag, List<int> data) async {
    final tagHash = (await _sha256.hash(utf8.encode(tag))).bytes;
    final combined = <int>[...tagHash, ...tagHash, ...data];
    return (await _sha256.hash(combined)).bytes;
  }

  static _EcPoint? _liftX(BigInt x) {
    if (x < BigInt.zero || x >= _p) return null;
    final c = (x.modPow(BigInt.from(3), _p) + BigInt.from(7)) % _p;
    final y = c.modPow(_pPlusOneDiv4, _p);
    if ((y * y) % _p != c) return null;
    return _EcPoint(x, y.isEven ? y : (_p - y));
  }

  static _EcPoint? _pointAdd(_EcPoint? p1, _EcPoint? p2) {
    if (p1 == null) return p2;
    if (p2 == null) return p1;
    if (p1.x == p2.x && p1.y != p2.y) return null;

    BigInt lam;
    if (p1.x == p2.x && p1.y == p2.y) {
      final num = (BigInt.from(3) * p1.x * p1.x) % _p;
      final den = (BigInt.two * p1.y).modInverse(_p);
      lam = (num * den) % _p;
    } else {
      final num = (p2.y - p1.y) % _p;
      final den = (p2.x - p1.x) % _p;
      lam = (num * den.modInverse(_p)) % _p;
    }

    final x3 = (lam * lam - p1.x - p2.x) % _p;
    final y3 = (lam * (p1.x - x3) - p1.y) % _p;
    return _EcPoint(x3, y3);
  }

  static _EcPoint _scalarMult(BigInt k, _EcPoint point) {
    _EcPoint? result;
    _EcPoint? addend = point;
    var scalar = k;
    while (scalar > BigInt.zero) {
      if (scalar.isOdd) {
        result = _pointAdd(result, addend);
      }
      addend = _pointAdd(addend, addend);
      scalar >>= 1;
    }
    return result!;
  }

  static BigInt _bytesToBigInt(List<int> bytes) {
    var result = BigInt.zero;
    for (final byte in bytes) {
      result = (result << 8) | BigInt.from(byte);
    }
    return result;
  }

  static List<int> _bigIntTo32Bytes(BigInt value) {
    final hex = value.toRadixString(16).padLeft(64, '0');
    return _hexToBytes(hex);
  }

  static List<int> _hexToBytes(String hex) {
    return List<int>.generate(
      hex.length ~/ 2,
      (i) => int.parse(hex.substring(i * 2, i * 2 + 2), radix: 16),
    );
  }

  static String _bytesToHex(List<int> bytes) {
    final buffer = StringBuffer();
    for (final byte in bytes) {
      buffer.write(byte.toRadixString(16).padLeft(2, '0'));
    }
    return buffer.toString();
  }
}

final class _EcPoint {
  const _EcPoint(this.x, this.y);

  final BigInt x;
  final BigInt y;
}
