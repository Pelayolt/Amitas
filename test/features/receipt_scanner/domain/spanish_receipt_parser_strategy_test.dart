import 'dart:math' as math;

import 'package:amitas/core/error/failure.dart';
import 'package:amitas/core/money/money.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill_item.dart';
import 'package:amitas/features/receipt_scanner/data/repositories/fake_ocr_repository.dart';
import 'package:amitas/features/receipt_scanner/domain/entities/raw_text_block.dart';
import 'package:amitas/features/receipt_scanner/domain/entities/text_bounding_box.dart';
import 'package:amitas/features/receipt_scanner/domain/strategies/spanish_receipt_parser_strategy.dart';
import 'package:test/test.dart';

void main() {
  const parser = SpanishReceiptParserStrategy();

  group('SpanishReceiptParserStrategy — Realistic Spanish receipts', () {
    test('parses Galician pulpería receipt with columns, IVA, and 1906 brand',
        () {
      final blocks = FakeOcrRepository.blocksForPreset(
        FakeReceiptPreset.galicianPulperia,
      );

      final result = parser.parse(blocks);
      expect(result.isSuccess, isTrue);

      final receipt = result.valueOrNull!;
      expect(receipt.merchantName, 'PULPERIA O FARO');
      expect(receipt.items, hasLength(5));
      expect(receipt.reportedTotal, const Money.fromCents(3960));
      expect(receipt.itemsSubtotal, const Money.fromCents(3960));
      expect(receipt.hasDiscrepancy, isFalse);
      expect(receipt.warnings, isEmpty);

      expect(receipt.items[0].name, 'PULPO A FEIRA');
      expect(receipt.items[0].quantity, 1);
      expect(receipt.items[0].totalPrice, const Money.fromCents(1950));
      expect(receipt.items[0].allocationMode, ItemAllocationMode.shared);

      expect(receipt.items[1].name, 'CAÑA ESTRELLA');
      expect(receipt.items[1].quantity, 4);
      expect(receipt.items[1].totalPrice, const Money.fromCents(1000));
      expect(receipt.items[1].allocationMode, ItemAllocationMode.perUnit);

      expect(receipt.items[2].name, '1906 RESERVA');
      expect(receipt.items[2].quantity, 2);
      expect(receipt.items[2].totalPrice, const Money.fromCents(640));

      expect(receipt.items[3].name, 'AGUA MINERAL 1,5L');
      expect(receipt.items[3].quantity, 1);
      expect(receipt.items[3].totalPrice, const Money.fromCents(220));

      expect(receipt.items[4].name, 'PAN Y SERVICIO');
      expect(receipt.items[4].quantity, 1);
      expect(receipt.items[4].totalPrice, const Money.fromCents(150));
    });

    test('parses 4-column TPV receipt with decimal quantities and discount',
        () {
      final blocks = FakeOcrRepository.blocksForPreset(
        FakeReceiptPreset.tpvWithDiscount,
      );

      final receipt = parser.parse(blocks).valueOrNull!;
      expect(receipt.merchantName, 'BRASERIA LA ESTRELLA');
      expect(receipt.items, hasLength(3));
      expect(receipt.items[0].name, 'ENTRECOT VACA GALLEGA');
      expect(receipt.items[0].quantity, 1);
      expect(receipt.items[0].totalPrice, const Money.fromCents(2200));

      expect(receipt.items[1].name, 'COPA RIOJA CRIANZA');
      expect(receipt.items[1].quantity, 2);
      expect(receipt.items[1].totalPrice, const Money.fromCents(700));

      expect(receipt.items[2].name, 'CROQUETAS JAMON');
      expect(receipt.items[2].quantity, 3);
      expect(receipt.items[2].totalPrice, const Money.fromCents(600));

      expect(receipt.itemsSubtotal, const Money.fromCents(3500));
      expect(receipt.detectedDiscount, const Money.fromCents(350));
      expect(receipt.netItemsTotal, const Money.fromCents(3150));
      expect(receipt.reportedTotal, const Money.fromCents(3150));
      expect(receipt.hasDiscrepancy, isFalse);
    });

    test(
        'parses supermarket receipt with 2-line packs, weight, tax codes '
        '& IVA', () {
      final blocks = FakeOcrRepository.blocksForPreset(
        FakeReceiptPreset.supermarketTicket,
      );

      final receipt = parser.parse(blocks).valueOrNull!;
      expect(receipt.merchantName, 'MERCADONA, S.A.');
      expect(receipt.items, hasLength(3));

      expect(receipt.items[0].name, 'LECHE ENTERA HACENDADO');
      expect(receipt.items[0].quantity, 1);
      expect(receipt.items[0].totalPrice, const Money.fromCents(95));

      expect(receipt.items[1].name, 'CERVEZA ESPECIAL 33CL');
      expect(receipt.items[1].quantity, 6);
      expect(receipt.items[1].totalPrice, const Money.fromCents(390));

      expect(receipt.items[2].name, 'JAMON SERRANO LONCHAS');
      expect(receipt.items[2].quantity, 1);
      expect(receipt.items[2].totalPrice, const Money.fromCents(450));

      expect(receipt.reportedTotal, const Money.fromCents(935));
      expect(receipt.hasDiscrepancy, isFalse);
    });
  });

  group('SpanishReceiptParserStrategy — Coordinate robustness & edge cases',
      () {
    test('produces identical results regardless of ML Kit block ordering', () {
      final original = FakeOcrRepository.blocksForPreset(
        FakeReceiptPreset.galicianPulperia,
      );
      // Simulate ML Kit emitting the entire left column first and the right
      // column prices afterwards in reversed order.
      final leftBlocks = original
          .where((b) => b.boundingBox.left < 400)
          .toList();
      final rightBlocks = original
          .where((b) => b.boundingBox.left >= 400)
          .toList()
          .reversed
          .toList();

      final parsedOriginal = parser.parse(original).valueOrNull!;
      final parsedShuffled =
          parser.parse([...leftBlocks, ...rightBlocks]).valueOrNull!;

      expect(parsedShuffled, equals(parsedOriginal));
    });

    test('compensates a 5-degree tilted receipt photo during row clustering',
        () {
      // At +5 degrees clockwise across dx=520px, right column drops by ~45px,
      // which equals a full row pitch (44px) in raw Y coordinates!
      const tiltDeg = 5.0;
      const rad = tiltDeg * math.pi / 180.0;
      final cosA = math.cos(rad);
      final sinA = math.sin(rad);

      RawTextBlock tiltedBlock(
        String text,
        double x,
        double y,
        double w,
        double h,
      ) {
        final cx = x + (w / 2);
        final cy = y + (h / 2);
        final tx = (cx * cosA) - (cy * sinA);
        final ty = (cx * sinA) + (cy * cosA);
        return RawTextBlock(
          text: text,
          boundingBox: TextBoundingBox(
            left: tx - (w / 2),
            top: ty - (h / 2),
            right: tx + (w / 2),
            bottom: ty + (h / 2),
          ),
          angle: tiltDeg,
        );
      }

      final blocks = [
        tiltedBlock('TABERNA DO MAR', 180, 40, 260, 34),
        tiltedBlock('1 CHIPIRONES', 40, 120, 220, 28),
        tiltedBlock('14,00', 560, 120, 90, 28),
        tiltedBlock('2 RIBEIRO', 40, 164, 200, 28),
        tiltedBlock('6,00', 560, 164, 90, 28),
        tiltedBlock('1 TARTA QUESO', 40, 208, 230, 28),
        tiltedBlock('5,50', 560, 208, 90, 28),
        tiltedBlock('TOTAL', 40, 270, 140, 34),
        tiltedBlock('25,50', 560, 270, 100, 34),
      ];

      final receipt = parser.parse(blocks).valueOrNull!;
      expect(receipt.items, hasLength(3));
      expect(receipt.items[0].name, 'CHIPIRONES');
      expect(receipt.items[0].totalPrice, const Money.fromCents(1400));
      expect(receipt.items[1].name, 'RIBEIRO');
      expect(receipt.items[1].quantity, 2);
      expect(receipt.items[1].totalPrice, const Money.fromCents(600));
      expect(receipt.items[2].name, 'TARTA QUESO');
      expect(receipt.items[2].totalPrice, const Money.fromCents(550));
      expect(receipt.reportedTotal, const Money.fromCents(2550));
      expect(receipt.hasDiscrepancy, isFalse);
    });

    test('handles dot decimals, OCR comma spaces, brand numbers, & split TOTAL',
        () {
      const blocks = [
        RawTextBlock(
          text: 'BAR CENTRAL',
          boundingBox: TextBoundingBox.fromLTWH(160, 20, 220, 32),
        ),
        // Brand year `1906` with NO leading quantity
        RawTextBlock(
          text: '1906 RESERVA ESPECIAL',
          boundingBox: TextBoundingBox.fromLTWH(40, 80, 320, 28),
        ),
        RawTextBlock(
          text: '3.20',
          boundingBox: TextBoundingBox.fromLTWH(560, 80, 80, 28),
        ),
        // Brand `7 UP` must not become qty 7 of `UP`
        RawTextBlock(
          text: '7 UP',
          boundingBox: TextBoundingBox.fromLTWH(40, 120, 120, 28),
        ),
        RawTextBlock(
          text: '2, 50',
          boundingBox: TextBoundingBox.fromLTWH(560, 120, 85, 28),
        ),
        // Whole euro price with `€` symbol
        RawTextBlock(
          text: 'MENU DEL DIA',
          boundingBox: TextBoundingBox.fromLTWH(40, 160, 240, 28),
        ),
        RawTextBlock(
          text: '12 €',
          boundingBox: TextBoundingBox.fromLTWH(560, 160, 80, 28),
        ),
        // Integer article count must NOT be mistaken for total amount
        RawTextBlock(
          text: 'TOTAL ARTICULOS: 3',
          boundingBox: TextBoundingBox.fromLTWH(40, 210, 260, 24),
        ),
        // Split TOTAL across two rows
        RawTextBlock(
          text: 'TOTAL A PAGAR',
          boundingBox: TextBoundingBox.fromLTWH(40, 250, 240, 34),
        ),
        RawTextBlock(
          text: '17,70 €',
          boundingBox: TextBoundingBox.fromLTWH(520, 294, 120, 34),
        ),
      ];

      final receipt = parser.parse(blocks).valueOrNull!;
      expect(receipt.items, hasLength(3));
      expect(receipt.items[0].name, '1906 RESERVA ESPECIAL');
      expect(receipt.items[0].quantity, 1);
      expect(receipt.items[0].totalPrice, const Money.fromCents(320));

      expect(receipt.items[1].name, '7 UP');
      expect(receipt.items[1].quantity, 1);
      expect(receipt.items[1].totalPrice, const Money.fromCents(250));

      expect(receipt.items[2].name, 'MENU DEL DIA');
      expect(receipt.items[2].quantity, 1);
      expect(receipt.items[2].totalPrice, const Money.fromCents(1200));

      expect(receipt.reportedTotal, const Money.fromCents(1770));
      expect(receipt.hasDiscrepancy, isFalse);
    });

    test('flags discrepancy warning when parsed sum differs from printed TOTAL',
        () {
      const blocks = [
        RawTextBlock(
          text: '1 TORTILLA',
          boundingBox: TextBoundingBox.fromLTWH(40, 80, 200, 28),
        ),
        RawTextBlock(
          text: '12,00',
          boundingBox: TextBoundingBox.fromLTWH(560, 80, 80, 28),
        ),
        RawTextBlock(
          text: 'TOTAL',
          boundingBox: TextBoundingBox.fromLTWH(40, 140, 120, 34),
        ),
        RawTextBlock(
          text: '15,50',
          boundingBox: TextBoundingBox.fromLTWH(560, 140, 80, 34),
        ),
      ];

      final receipt = parser.parse(blocks).valueOrNull!;
      expect(receipt.hasDiscrepancy, isTrue);
      expect(receipt.totalDiscrepancy, const Money.fromCents(-350));
      expect(receipt.warnings, hasLength(1));
    });
  });

  group('SpanishReceiptParserStrategy — Error handling (never throws)', () {
    test('returns OcrFailure on empty or separator-only blocks', () {
      expect(
        parser.parse(const []).failureOrNull,
        isA<OcrFailure>().having((f) => f.code, 'code', 'ocr_empty_receipt'),
      );

      const noise = [
        RawTextBlock(
          text: '----------',
          boundingBox: TextBoundingBox.fromLTWH(0, 0, 500, 10),
        ),
        RawTextBlock(
          text: '   ',
          boundingBox: TextBoundingBox.fromLTWH(0, 20, 500, 10),
        ),
      ];
      expect(
        parser.parse(noise).failureOrNull?.code,
        'ocr_empty_receipt',
      );
    });

    test('returns OcrFailure when no priced items are detected', () {
      const blocks = [
        RawTextBlock(
          text: 'GRACIAS POR SU VISITA',
          boundingBox: TextBoundingBox.fromLTWH(40, 40, 300, 28),
        ),
        RawTextBlock(
          text: 'NIF: B12345678',
          boundingBox: TextBoundingBox.fromLTWH(40, 80, 200, 28),
        ),
      ];
      expect(
        parser.parse(blocks).failureOrNull?.code,
        'ocr_no_items_found',
      );
    });

    test('returns ValidationFailure on invalid currency code', () {
      final blocks = FakeOcrRepository.blocksForPreset(
        FakeReceiptPreset.galicianPulperia,
      );
      expect(
        parser.parse(blocks, currencyCode: 'EURO').failureOrNull,
        isA<ValidationFailure>()
            .having((f) => f.code, 'code', 'invalid_currency'),
      );
    });
  });
}
