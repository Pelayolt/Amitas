import 'dart:convert';
import 'dart:io';

import 'package:amitas/core/error/failure.dart';
import 'package:amitas/core/money/money.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill_adjustment.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill_item.dart';
import 'package:amitas/features/p2p_session/data/codecs/gzip_base64url_payload_compressor.dart';
import 'package:amitas/features/p2p_session/domain/entities/stateless_bill_payload.dart';
import 'package:amitas/features/p2p_session/domain/usecases/decode_guest_invite_link_use_case.dart';
import 'package:amitas/features/p2p_session/domain/usecases/generate_guest_invite_link_use_case.dart';
import 'package:test/test.dart';

void main() {
  final compressor = GzipBase64UrlPayloadCompressor();
  final generateUseCase = GenerateGuestInviteLinkUseCase(
    compressor: compressor,
  );
  final decodeUseCase = DecodeGuestInviteLinkUseCase(compressor);
  final now = DateTime.utc(2026, 12, 21, 16, 30);

  Bill buildSampleBill() {
    return Bill(
      id: 'b_qr_1',
      title: 'Pulpería O Faro',
      createdAt: now,
      items: const [
        BillItem(
          id: 'i_1',
          name: 'Pulpo á feira',
          totalPrice: Money.fromCents(1950),
        ),
        BillItem(
          id: 'i_2',
          name: 'Caña Estrella',
          quantity: 4,
          totalPrice: Money.fromCents(1000),
        ),
        BillItem(
          id: 'i_3',
          name: '1906 Reserva',
          quantity: 2,
          totalPrice: Money.fromCents(640),
        ),
        BillItem(
          id: 'i_4',
          name: 'Agua mineral 1,5L',
          totalPrice: Money.fromCents(220),
        ),
        BillItem(
          id: 'i_5',
          name: 'Pan y servicio',
          totalPrice: Money.fromCents(150),
        ),
      ],
      discount: const FixedAmountAdjustment.discount(
        amount: Money.fromCents(350),
      ),
      tip: const PercentageAdjustment.tipPercent(10),
      tipAfterDiscount: false,
    );
  }

  group('Stateless guest invite link (GZip + Base64URL)', () {
    test('embeds room, key, and compressed bill strictly in URL # fragment',
        () {
      final bill = buildSampleBill();
      final result = generateUseCase(
        bill: bill,
        baseUrl: 'https://pelayo.github.io/amitas/',
      );
      expect(result.isSuccess, isTrue);

      final link = result.valueOrNull!;
      // Zero query params sent to any server: everything lives after `#`.
      expect(link.uri.query, isEmpty);
      expect(link.uri.scheme, 'https');
      expect(link.uri.host, 'pelayo.github.io');
      expect(link.uri.fragment, contains('room='));
      expect(link.uri.fragment, contains('&key='));
      expect(link.uri.fragment, contains('&data='));
      expect(link.compressedBytes, lessThan(link.rawJsonBytes));
      expect(link.isQrCompact, isTrue);

      // Verify GZip magic header bytes (`0x1F 0x8B`) inside Base64URL data.
      final rawGzip = base64Url.decode(
        base64Url.normalize(link.compressedData),
      );
      expect(rawGzip[0], 0x1f);
      expect(rawGzip[1], 0x8b);

      // Lossless round-trip decode.
      final decoded = decodeUseCase(link.urlString).valueOrNull!;
      expect(decoded.roomId, link.roomId);
      expect(decoded.secretKey, link.secretKey);
      expect(
        decoded.payload,
        equals(StatelessBillPayload.fromBill(bill)),
      );
    });

    test('rejects empty bill, invalid baseUrl, and corrupted payloads safely',
        () {
      final emptyBill = Bill(id: 'empty', createdAt: now);
      expect(
        generateUseCase(bill: emptyBill).failureOrNull,
        isA<ValidationFailure>()
            .having((f) => f.code, 'code', 'empty_bill_items'),
      );

      final validBill = buildSampleBill();
      expect(
        generateUseCase(bill: validBill, baseUrl: 'not-a-url').failureOrNull,
        isA<ValidationFailure>()
            .having((f) => f.code, 'code', 'invalid_base_url'),
      );

      expect(
        decodeUseCase('https://a.io/#room=r1&key=k1&data=INVALID!!!')
            .failureOrNull,
        isA<P2pFailure>()
            .having((f) => f.code, 'code', 'payload_decompress_failed'),
      );

      expect(
        decodeUseCase('https://a.io/#room=r1').failureOrNull,
        isA<P2pFailure>()
            .having((f) => f.code, 'code', 'missing_invite_params'),
      );
    });

    test('interoperates end-to-end with /web_guest/codec.js via Node.js',
        () async {
      final bill = buildSampleBill();
      final link = generateUseCase(
        bill: bill,
        baseUrl: 'https://pelayo.github.io/amitas/',
        roomId: 'mesa_test_42',
        secretKey: 'super_secret_256_key',
      ).valueOrNull!;

      const jsScript = '''
import { parseInviteHash, compressPayload } from './web_guest/codec.js';
import { calculateGuestTotals } from './web_guest/money.js';

const hash = process.argv[1];
const parsed = await parseInviteHash(hash);
const totals = calculateGuestTotals(parsed.bill, {
  i_1: { mode: 'fraction', numerator: 1, denominator: 3 },
  i_2: { mode: 'units', units: 2 },
});
const reencoded = await compressPayload(JSON.stringify({
  v: 1,
  t: parsed.bill.title,
  c: parsed.bill.currencyCode,
  i: parsed.bill.items.map((x) => [x.id, x.name, x.cents, x.qty, x.mode === 'perUnit' ? 1 : 0]),
  d: parsed.bill.discount,
  p: parsed.bill.tip,
  ta: parsed.bill.tipAfterDiscount ? 1 : 0,
}));
console.log(JSON.stringify({
  roomId: parsed.roomId,
  secretKey: parsed.secretKey,
  title: parsed.bill.title,
  itemCount: parsed.bill.items.length,
  guestItemsSubtotalCents: totals.guestItemsSubtotalCents,
  reencoded,
}));
''';

      final proc = await Process.run(
        'node',
        ['--input-type=module', '-e', jsScript, '#${link.uri.fragment}'],
        stdoutEncoding: utf8,
        stderrEncoding: utf8,
      );
      expect(
        proc.exitCode,
        0,
        reason: 'Node stderr: ${proc.stderr}',
      );

      final output = jsonDecode(proc.stdout as String) as Map<String, Object?>;
      expect(output['roomId'], 'mesa_test_42');
      expect(output['secretKey'], 'super_secret_256_key');
      expect(output['title'], 'Pulpería O Faro');
      expect(output['itemCount'], 5);
      // 1/3 of 1950 (650) + 2/4 of 1000 (500) = 1150 cents.
      expect(output['guestItemsSubtotalCents'], 1150);

      // Verify Dart decodes the payload compressed by JS CompressionStream!
      final jsReencoded = output['reencoded']! as String;
      final roundTripFromJs = decodeUseCase(
        '#room=mesa_test_42&key=super_secret_256_key&data=$jsReencoded',
      );
      expect(roundTripFromJs.isSuccess, isTrue);
      expect(
        roundTripFromJs.valueOrNull!.payload,
        equals(StatelessBillPayload.fromBill(bill)),
      );
    });
  });
}
