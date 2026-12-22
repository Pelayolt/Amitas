import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:amitas/features/p2p_session/data/crypto/aes_gcm_signaling_crypto.dart';
import 'package:amitas/features/p2p_session/data/crypto/nostr_bip340_signer.dart';
import 'package:amitas/features/p2p_session/data/signaling/nostr_relay_signaling_client.dart';
import 'package:test/test.dart';

void main() {
  final crypto = AesGcmSignalingCrypto();
  final signer = NostrBip340Signer();

  // Official BIP-340 test vector #0
  const bip340PrivKey0 =
      '0000000000000000000000000000000000000000000000000000000000000003';
  const bip340PubKey0 =
      'f9308a019258c31049344f85f89d5229b531c845836f99b08601f113bce036f9';
  const bip340ExpectedSig0 =
      'e907831f80848d1069a5371b402410364bdf1c5f8307b0084c55f1ce2dca8215'
      '25f66a4a85ea8b71e482a74f382d2ce5ebeee8fdb2172f477df4900d310536c0';

  group('AesGcmSignalingCrypto & NostrBip340Signer', () {
    test('encrypts/decrypts AES-256-GCM and rejects tampered key or room AAD',
        () async {
      final key256 = base64UrlEncode(List<int>.generate(32, (i) => i + 1))
          .replaceAll('=', '');

      final enc = await crypto.encrypt(
        plaintext: '{"s":"OFFER","sdp":"v=0..."}',
        secretKeyBase64Url: key256,
        roomId: 'room_galicia',
      );
      expect(enc.isSuccess, isTrue);

      final dec = await crypto.decrypt(
        ciphertextBase64Url: enc.valueOrNull!,
        secretKeyBase64Url: key256,
        roomId: 'room_galicia',
      );
      expect(dec.valueOrNull, '{"s":"OFFER","sdp":"v=0..."}');

      // Wrong room AAD must fail authentication!
      final wrongRoom = await crypto.decrypt(
        ciphertextBase64Url: enc.valueOrNull!,
        secretKeyBase64Url: key256,
        roomId: 'other_room',
      );
      expect(wrongRoom.failureOrNull?.code, 'signaling_auth_failed');

      // Wrong key must fail authentication!
      final wrongKey = await crypto.decrypt(
        ciphertextBase64Url: enc.valueOrNull!,
        secretKeyBase64Url: 'different_key',
        roomId: 'room_galicia',
      );
      expect(wrongKey.failureOrNull?.code, 'signaling_auth_failed');
    });

    test('matches official BIP-340 Schnorr test vector #0 byte-for-byte',
        () async {
      expect(signer.derivePublicKeyHex(bip340PrivKey0), bip340PubKey0);

      final zero32 = List<int>.filled(32, 0);
      final sig = await signer.signSchnorrHex(
        message32Bytes: zero32,
        privateKeyHex: bip340PrivKey0,
        auxRand: zero32,
      );
      expect(sig, bip340ExpectedSig0);

      final isValid = await signer.verifySchnorrHex(
        message32Bytes: zero32,
        publicKeyHex: bip340PubKey0,
        signatureHex: sig,
      );
      expect(isValid, isTrue);
    });

    test('interoperates Dart <-> JS (WebCrypto AES-GCM & Nostr BIP-340)',
        () async {
      final secretKey = base64UrlEncode(List<int>.generate(32, (i) => 200 - i))
          .replaceAll('=', '');
      const roomId = 'mesa_interop_99';
      const dartPlaintext = r'{"s":"ANSWER","to":"g_1","sdp":"v=0\r\n"}';

      final dartTopic = await crypto.deriveRoomTopicHash(
        roomId: roomId,
        secretKeyBase64Url: secretKey,
      );
      final dartCipher = (await crypto.encrypt(
        plaintext: dartPlaintext,
        secretKeyBase64Url: secretKey,
        roomId: roomId,
      ))
          .valueOrNull!;
      final dartPriv = signer.generatePrivateKeyHex();
      final dartEvent = await signer.buildSignedEvent(
        privateKeyHex: dartPriv,
        roomTopicHash: dartTopic,
        encryptedContent: dartCipher,
      );

      const jsScript = '''
import {
  deriveRoomTopicHash,
  encryptSignal,
  decryptSignal,
  generatePrivateKeyHex,
  buildSignedNostrEvent,
  verifySchnorrHex,
} from './web_guest/crypto.js';

const input = JSON.parse(process.argv[1]);
const jsTopic = await deriveRoomTopicHash(input.roomId, input.secretKey);
const decryptedFromDart = await decryptSignal(
  input.dartEvent.content,
  input.secretKey,
  input.roomId,
);
const idBytes = new Uint8Array(
  input.dartEvent.id.match(/.{2}/g).map((h) => parseInt(h, 16)),
);
const dartSigValidInJs = await verifySchnorrHex(
  idBytes,
  input.dartEvent.pubkey,
  input.dartEvent.sig,
);

const jsPriv = generatePrivateKeyHex();
const jsCipher = await encryptSignal(
  JSON.stringify({ s: 'OFFER', peerId: 'g_js', sdp: 'v=0 offer' }),
  input.secretKey,
  input.roomId,
);
const jsEvent = await buildSignedNostrEvent({
  privateKeyHex: jsPriv,
  roomTopicHash: jsTopic,
  encryptedContent: jsCipher,
});

console.log(JSON.stringify({
  jsTopic,
  decryptedFromDart,
  dartSigValidInJs,
  jsEvent,
}));
''';

      final payloadArg = jsonEncode({
        'roomId': roomId,
        'secretKey': secretKey,
        'dartEvent': dartEvent,
      });

      final proc = await Process.run(
        'node',
        ['--input-type=module', '-e', jsScript, payloadArg],
        stdoutEncoding: utf8,
        stderrEncoding: utf8,
      );
      expect(proc.exitCode, 0, reason: 'Node stderr: ${proc.stderr}');

      final out = jsonDecode(proc.stdout as String) as Map<String, Object?>;
      expect(out['jsTopic'], dartTopic);
      expect(out['decryptedFromDart'], dartPlaintext);
      expect(out['dartSigValidInJs'], isTrue);

      // Verify Dart authenticates & decrypts the Nostr event signed by JS!
      final jsEvent = out['jsEvent']! as Map<String, Object?>;
      final jsIdHex = jsEvent['id']! as String;
      final jsIdBytes = List<int>.generate(
        jsIdHex.length ~/ 2,
        (i) => int.parse(jsIdHex.substring(i * 2, i * 2 + 2), radix: 16),
      );
      final jsSigValidInDart = await signer.verifySchnorrHex(
        message32Bytes: jsIdBytes,
        publicKeyHex: jsEvent['pubkey']! as String,
        signatureHex: jsEvent['sig']! as String,
      );
      expect(jsSigValidInDart, isTrue);

      final decryptedFromJs = await crypto.decrypt(
        ciphertextBase64Url: jsEvent['content']! as String,
        secretKeyBase64Url: secretKey,
        roomId: roomId,
      );
      expect(decryptedFromJs.isSuccess, isTrue);
      expect(
        jsonDecode(decryptedFromJs.valueOrNull!),
        {'s': 'OFFER', 'peerId': 'g_js', 'sdp': 'v=0 offer'},
      );
    });
  });

  group('NostrRelaySignalingClient teardown resilience', () {
    test(
        'disconnects cleanly across multiple live relays and a stalled socket '
        'without ConcurrentModificationError or hanging', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final openSockets = <WebSocket>[];
      final serverSub = server.listen((request) async {
        final ws = await WebSocketTransformer.upgrade(request);
        openSockets.add(ws);
        ws.listen((_) {});
      });

      // Stalled TCP listener that accepts connections but never answers the
      // WebSocket upgrade handshake (simulates an unresponsive Nostr relay).
      final stalledServer = await ServerSocket.bind(
        InternetAddress.loopbackIPv4,
        0,
      );
      final stalledSockets = <Socket>[];
      final stalledSub = stalledServer.listen(stalledSockets.add);

      final client = NostrRelaySignalingClient(
        crypto: crypto,
        signer: signer,
        relayUrls: [
          'ws://127.0.0.1:${server.port}/r1',
          'ws://127.0.0.1:${server.port}/r2',
          'ws://127.0.0.1:${server.port}/r3',
          'ws://127.0.0.1:${stalledServer.port}/stalled',
        ],
      );

      final relayCounts = <int>[];
      final countSub = client.connectedRelayCountStream.listen(relayCounts.add);

      try {
        final key256 = base64UrlEncode(List<int>.generate(32, (i) => i + 7))
            .replaceAll('=', '');
        await client.connect(
          roomId: 'room_teardown',
          secretKeyBase64Url: key256,
        );

        // Give all 3 healthy loopback relays a moment to finish handshake.
        for (var i = 0; i < 20 && client.connectedRelayCount < 3; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 25));
        }
        expect(client.connectedRelayCount, 3);

        // Regression: previously iterating _allChannels.values while onDone
        // removed entries threw ConcurrentModificationError and stalled close!
        final watch = Stopwatch()..start();
        await client.disconnect();
        watch.stop();

        expect(client.connectedRelayCount, 0);
        expect(relayCounts.last, 0);
        expect(watch.elapsedMilliseconds, lessThan(2000));
      } finally {
        await countSub.cancel();
        await client.dispose();
        await serverSub.cancel();
        for (final ws in openSockets) {
          await ws.close();
        }
        await server.close(force: true);
        await stalledSub.cancel();
        for (final s in stalledSockets) {
          s.destroy();
        }
        await stalledServer.close();
      }
    });
  });
}
