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
      final leftBlocks =
          original.where((b) => b.boundingBox.left < 400).toList();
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

    test(
        'recovers exact dish-price alignment on tilted photo even when ML Kit '
        'reports angle=0 for all lines', () {
      const tiltDeg = 4.5;
      const rad = tiltDeg * math.pi / 180.0;
      final cosA = math.cos(rad);
      final sinA = math.sin(rad);

      RawTextBlock tiltedZeroAngle(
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
          // Explicitly omit skew angle to test multi-angle sweep optimizer!
        );
      }

      final blocks = [
        tiltedZeroAngle('MESON DO PORTO', 160, 40, 260, 32),
        tiltedZeroAngle('1 NAVAJAS PLANCHA', 40, 120, 260, 26),
        tiltedZeroAngle('16,00', 580, 120, 80, 26),
        tiltedZeroAngle('2 ALBARIÑO COPA', 40, 156, 250, 26),
        tiltedZeroAngle('7,00', 580, 156, 80, 26),
        tiltedZeroAngle('1 FLAN CASERO', 40, 192, 220, 26),
        tiltedZeroAngle('4,50', 580, 192, 80, 26),
        tiltedZeroAngle('TOTAL', 40, 250, 120, 34),
        tiltedZeroAngle('27,50', 580, 250, 90, 34),
      ];

      final receipt = parser.parse(blocks).valueOrNull!;
      expect(receipt.items, hasLength(3));
      expect(receipt.items[0].name, 'NAVAJAS PLANCHA');
      expect(receipt.items[0].totalPrice, const Money.fromCents(1600));
      expect(receipt.items[1].name, 'ALBARIÑO COPA');
      expect(receipt.items[1].quantity, 2);
      expect(receipt.items[1].totalPrice, const Money.fromCents(700));
      expect(receipt.items[2].name, 'FLAN CASERO');
      expect(receipt.items[2].totalPrice, const Money.fromCents(450));
      expect(receipt.reportedTotal, const Money.fromCents(2750));
      expect(receipt.hasDiscrepancy, isFalse);
    });

    test(
        'heals thermal OCR noise (12,50E, 12,5O, l,80, 19 50, IVA 10% column, '
        'trailing minus) and filters boilerplate/zero lines', () {
      const blocks = [
        RawTextBlock(
          text: 'RESTAURANTE MARUXA',
          boundingBox: TextBoundingBox.fromLTWH(160, 20, 300, 34),
        ),
        // Boilerplate with OCR dot in time must NOT become an item
        RawTextBlock(
          text: 'FECHA 21/12/2026 14.30',
          boundingBox: TextBoundingBox.fromLTWH(40, 62, 320, 24),
        ),
        RawTextBlock(
          text: 'MESA 12',
          boundingBox: TextBoundingBox.fromLTWH(40, 90, 140, 24),
        ),
        // Standalone header TOTAL before any items must NOT halt parsing!
        RawTextBlock(
          text: 'TOTAL',
          boundingBox: TextBoundingBox.fromLTWH(560, 118, 90, 24),
        ),
        // `E` misread for `€` + trailing IVA% column
        RawTextBlock(
          text: '1 PULPO A LA BRASA',
          boundingBox: TextBoundingBox.fromLTWH(40, 152, 260, 28),
        ),
        RawTextBlock(
          text: '19,50E 10%',
          boundingBox: TextBoundingBox.fromLTWH(500, 152, 160, 28),
        ),
        // `O` misread for `0` + `(21%)`
        RawTextBlock(
          text: '2 COPA RIBERA',
          boundingBox: TextBoundingBox.fromLTWH(40, 188, 220, 28),
        ),
        RawTextBlock(
          text: '7,5O (21%)',
          boundingBox: TextBoundingBox.fromLTWH(500, 188, 160, 28),
        ),
        // `l` misread for `1` + apostrophe decimal
        RawTextBlock(
          text: '1 CAFE CON LECHE',
          boundingBox: TextBoundingBox.fromLTWH(40, 224, 240, 28),
        ),
        RawTextBlock(
          text: "l'80",
          boundingBox: TextBoundingBox.fromLTWH(560, 224, 90, 28),
        ),
        // Faded comma inside rightmost price block (`2 50`)
        RawTextBlock(
          text: '1 AGUA CON GAS',
          boundingBox: TextBoundingBox.fromLTWH(40, 260, 240, 28),
        ),
        RawTextBlock(
          text: '2 50',
          boundingBox: TextBoundingBox.fromLTWH(560, 260, 90, 28),
        ),
        // Zero-price modifier should be skipped
        RawTextBlock(
          text: 'SIN HIELO',
          boundingBox: TextBoundingBox.fromLTWH(40, 294, 160, 24),
        ),
        RawTextBlock(
          text: '0,00',
          boundingBox: TextBoundingBox.fromLTWH(560, 294, 80, 24),
        ),
        // Trailing minus discount (`3,30-`)
        RawTextBlock(
          text: 'DTO CLIENTE',
          boundingBox: TextBoundingBox.fromLTWH(40, 328, 200, 28),
        ),
        RawTextBlock(
          text: '3,30-',
          boundingBox: TextBoundingBox.fromLTWH(560, 328, 90, 28),
        ),
        RawTextBlock(
          text: 'TOTAL A PAGAR',
          boundingBox: TextBoundingBox.fromLTWH(40, 372, 240, 34),
        ),
        RawTextBlock(
          text: '€28,00',
          boundingBox: TextBoundingBox.fromLTWH(540, 372, 110, 34),
        ),
      ];

      final receipt = parser.parse(blocks).valueOrNull!;
      expect(receipt.items, hasLength(4));
      expect(receipt.items[0].name, 'PULPO A LA BRASA');
      expect(receipt.items[0].totalPrice, const Money.fromCents(1950));
      expect(receipt.items[1].name, 'COPA RIBERA');
      expect(receipt.items[1].quantity, 2);
      expect(receipt.items[1].totalPrice, const Money.fromCents(750));
      expect(receipt.items[2].name, 'CAFE CON LECHE');
      expect(receipt.items[2].totalPrice, const Money.fromCents(180));
      expect(receipt.items[3].name, 'AGUA CON GAS');
      expect(receipt.items[3].totalPrice, const Money.fromCents(250));
      expect(receipt.detectedDiscount, const Money.fromCents(330));
      expect(receipt.reportedTotal, const Money.fromCents(2800));
      expect(receipt.hasDiscrepancy, isFalse);
    });

    test(
        'supports DESC QTY P.UNIT TOTAL, wrapped 2-line dish names, barcodes, '
        'and Mercadona 2-line bare unit price', () {
      const blocks = [
        RawTextBlock(
          text: 'TABERNA MODERNA',
          boundingBox: TextBoundingBox.fromLTWH(160, 20, 280, 32),
        ),
        RawTextBlock(
          text: 'CONCEPTO   CANT   P.U.   IMPORTE',
          boundingBox: TextBoundingBox.fromLTWH(40, 70, 580, 24),
        ),
        // Format: DESC  QTY  P.UNIT  TOTAL
        RawTextBlock(
          text: 'CAÑA ESTRELLA',
          boundingBox: TextBoundingBox.fromLTWH(40, 108, 220, 28),
        ),
        RawTextBlock(
          text: '4',
          boundingBox: TextBoundingBox.fromLTWH(340, 108, 30, 28),
        ),
        RawTextBlock(
          text: '2,50',
          boundingBox: TextBoundingBox.fromLTWH(430, 108, 70, 28),
        ),
        RawTextBlock(
          text: '10,00',
          boundingBox: TextBoundingBox.fromLTWH(550, 108, 90, 28),
        ),
        // Wrapped 2-line dish name
        RawTextBlock(
          text: '1 ZAMBURIÑAS A LA',
          boundingBox: TextBoundingBox.fromLTWH(40, 146, 260, 28),
        ),
        RawTextBlock(
          text: 'PLANCHA',
          boundingBox: TextBoundingBox.fromLTWH(40, 178, 140, 28),
        ),
        RawTextBlock(
          text: '16,50',
          boundingBox: TextBoundingBox.fromLTWH(550, 178, 90, 28),
        ),
        // Mercadona 2-line bare unit price (`4 CERVEZA LATA` + `0,42  1,68`)
        RawTextBlock(
          text: '4 CERVEZA LATA',
          boundingBox: TextBoundingBox.fromLTWH(40, 218, 240, 28),
        ),
        RawTextBlock(
          text: '0,42',
          boundingBox: TextBoundingBox.fromLTWH(430, 250, 70, 28),
        ),
        RawTextBlock(
          text: '1,68',
          boundingBox: TextBoundingBox.fromLTWH(560, 250, 80, 28),
        ),
        // Leading 12-digit barcode stripped
        RawTextBlock(
          text: '841007647210 COCA COLA ZERO',
          boundingBox: TextBoundingBox.fromLTWH(40, 290, 380, 28),
        ),
        RawTextBlock(
          text: '1,85',
          boundingBox: TextBoundingBox.fromLTWH(560, 290, 80, 28),
        ),
        RawTextBlock(
          text: 'TOTAL',
          boundingBox: TextBoundingBox.fromLTWH(40, 340, 120, 34),
        ),
        RawTextBlock(
          text: '30,03',
          boundingBox: TextBoundingBox.fromLTWH(550, 340, 90, 34),
        ),
      ];

      final receipt = parser.parse(blocks).valueOrNull!;
      expect(receipt.items, hasLength(4));
      expect(receipt.items[0].name, 'CAÑA ESTRELLA');
      expect(receipt.items[0].quantity, 4);
      expect(receipt.items[0].totalPrice, const Money.fromCents(1000));

      expect(receipt.items[1].name, 'ZAMBURIÑAS A LA PLANCHA');
      expect(receipt.items[1].quantity, 1);
      expect(receipt.items[1].totalPrice, const Money.fromCents(1650));

      expect(receipt.items[2].name, 'CERVEZA LATA');
      expect(receipt.items[2].quantity, 4);
      expect(receipt.items[2].totalPrice, const Money.fromCents(168));

      expect(receipt.items[3].name, 'COCA COLA ZERO');
      expect(receipt.items[3].quantity, 1);
      expect(receipt.items[3].totalPrice, const Money.fromCents(185));

      expect(receipt.reportedTotal, const Money.fromCents(3003));
      expect(receipt.hasDiscrepancy, isFalse);
    });

    test(
        'never treats garbled/spaced TOTAL, TOTAL (IVA INCL.), or Portuguese '
        'Chapitô totals/payments as dishes while preserving TOSTA/TORTA', () {
      const blocks = [
        RawTextBlock(
          text: 'CHAPITO A MESA',
          boundingBox: TextBoundingBox.fromLTWH(160, 20, 280, 32),
        ),
        RawTextBlock(
          text: 'Agua 0.5 13%',
          boundingBox: TextBoundingBox.fromLTWH(40, 80, 240, 28),
        ),
        RawTextBlock(
          text: '1,90',
          boundingBox: TextBoundingBox.fromLTWH(560, 80, 80, 28),
        ),
        RawTextBlock(
          text: 'Chourico 13%',
          boundingBox: TextBoundingBox.fromLTWH(40, 118, 220, 28),
        ),
        RawTextBlock(
          text: '7,50',
          boundingBox: TextBoundingBox.fromLTWH(560, 118, 80, 28),
        ),
        RawTextBlock(
          text: 'TOSTA DE JAMON',
          boundingBox: TextBoundingBox.fromLTWH(40, 156, 260, 28),
        ),
        RawTextBlock(
          text: '6,80',
          boundingBox: TextBoundingBox.fromLTWH(560, 156, 80, 28),
        ),
        RawTextBlock(
          text: 'TORTA DE QUESO',
          boundingBox: TextBoundingBox.fromLTWH(40, 194, 260, 28),
        ),
        RawTextBlock(
          text: '5,50',
          boundingBox: TextBoundingBox.fromLTWH(560, 194, 80, 28),
        ),
        // Wide-spaced / garbled TOTAL with dots & VAT-included label
        RawTextBlock(
          text: 'T 0 T A L (IVA INCL.)....',
          boundingBox: TextBoundingBox.fromLTWH(40, 248, 360, 34),
        ),
        RawTextBlock(
          text: '21,70',
          boundingBox: TextBoundingBox.fromLTWH(550, 248, 90, 34),
        ),
        RawTextBlock(
          text: 'MULTIBANCO',
          boundingBox: TextBoundingBox.fromLTWH(40, 290, 200, 26),
        ),
        RawTextBlock(
          text: '21,70',
          boundingBox: TextBoundingBox.fromLTWH(550, 290, 90, 26),
        ),
      ];

      final receipt = parser.parse(blocks).valueOrNull!;
      expect(receipt.items, hasLength(4));
      expect(receipt.items[0].name, 'Agua 0.5');
      expect(receipt.items[1].name, 'Chourico');
      expect(receipt.items[2].name, 'TOSTA DE JAMON');
      expect(receipt.items[3].name, 'TORTA DE QUESO');
      expect(receipt.reportedTotal, const Money.fromCents(2170));
      expect(receipt.hasDiscrepancy, isFalse);
    });

    test(
        'mathematically catches an unrecognized TOTAL line + tender/change via '
        'prefix-sum reconciliation without false positives on real dishes', () {
      // Case 1: completely unrecognized summary word + cash tender & change
      const garbledTotalBlocks = [
        RawTextBlock(
          text: '1 AGUA',
          boundingBox: TextBoundingBox.fromLTWH(40, 80, 180, 28),
        ),
        RawTextBlock(
          text: '2,00',
          boundingBox: TextBoundingBox.fromLTWH(560, 80, 80, 28),
        ),
        RawTextBlock(
          text: '1 CROQUETAS',
          boundingBox: TextBoundingBox.fromLTWH(40, 118, 220, 28),
        ),
        RawTextBlock(
          text: '8,50',
          boundingBox: TextBoundingBox.fromLTWH(560, 118, 80, 28),
        ),
        RawTextBlock(
          text: '1 PULPO',
          boundingBox: TextBoundingBox.fromLTWH(40, 156, 180, 28),
        ),
        RawTextBlock(
          text: '18,20',
          boundingBox: TextBoundingBox.fromLTWH(560, 156, 80, 28),
        ),
        // Unrecognized garbled total word whose price == 2,00 + 8,50 + 18,20
        RawTextBlock(
          text: 'XYZ FIN',
          boundingBox: TextBoundingBox.fromLTWH(40, 206, 180, 36),
        ),
        RawTextBlock(
          text: '28,70',
          boundingBox: TextBoundingBox.fromLTWH(550, 206, 90, 36),
        ),
        // Unrecognized tender & change lines (30,00 - 28,70 == 1,30)
        RawTextBlock(
          text: 'MET',
          boundingBox: TextBoundingBox.fromLTWH(40, 250, 120, 26),
        ),
        RawTextBlock(
          text: '30,00',
          boundingBox: TextBoundingBox.fromLTWH(550, 250, 90, 26),
        ),
        RawTextBlock(
          text: 'DEV',
          boundingBox: TextBoundingBox.fromLTWH(40, 284, 120, 26),
        ),
        RawTextBlock(
          text: '1,30',
          boundingBox: TextBoundingBox.fromLTWH(560, 284, 80, 26),
        ),
      ];

      final garbled = parser.parse(garbledTotalBlocks).valueOrNull!;
      expect(garbled.items, hasLength(3));
      expect(garbled.reportedTotal, const Money.fromCents(2870));
      expect(garbled.hasDiscrepancy, isFalse);

      // Case 2 (Safety check): two identical-price dishes with no TOTAL must
      // BOTH be preserved!
      const twoEqualDishes = [
        RawTextBlock(
          text: '1 PULPO',
          boundingBox: TextBoundingBox.fromLTWH(40, 80, 180, 28),
        ),
        RawTextBlock(
          text: '12,50',
          boundingBox: TextBoundingBox.fromLTWH(560, 80, 80, 28),
        ),
        RawTextBlock(
          text: '1 CALAMARES',
          boundingBox: TextBoundingBox.fromLTWH(40, 118, 220, 28),
        ),
        RawTextBlock(
          text: '12,50',
          boundingBox: TextBoundingBox.fromLTWH(560, 118, 80, 28),
        ),
      ];
      final safeEqual = parser.parse(twoEqualDishes).valueOrNull!;
      expect(safeEqual.items, hasLength(2));
      expect(safeEqual.itemsSubtotal, const Money.fromCents(2500));

      // Case 3 (Safety check): 2,00 + 2,00 + TAPA 4,00 + TOTAL 8,00 must keep
      // TAPA 4,00 because TOTAL 8,00 already reconciles all 3!
      const additiveRealDish = [
        RawTextBlock(
          text: '1 AGUA',
          boundingBox: TextBoundingBox.fromLTWH(40, 80, 160, 28),
        ),
        RawTextBlock(
          text: '2,00',
          boundingBox: TextBoundingBox.fromLTWH(560, 80, 80, 28),
        ),
        RawTextBlock(
          text: '1 PAN',
          boundingBox: TextBoundingBox.fromLTWH(40, 118, 160, 28),
        ),
        RawTextBlock(
          text: '2,00',
          boundingBox: TextBoundingBox.fromLTWH(560, 118, 80, 28),
        ),
        RawTextBlock(
          text: '1 TAPA JAMON',
          boundingBox: TextBoundingBox.fromLTWH(40, 156, 220, 28),
        ),
        RawTextBlock(
          text: '4,00',
          boundingBox: TextBoundingBox.fromLTWH(560, 156, 80, 28),
        ),
        RawTextBlock(
          text: 'TOTAL',
          boundingBox: TextBoundingBox.fromLTWH(40, 206, 140, 34),
        ),
        RawTextBlock(
          text: '8,00',
          boundingBox: TextBoundingBox.fromLTWH(560, 206, 80, 34),
        ),
      ];
      final safeAdditive = parser.parse(additiveRealDish).valueOrNull!;
      expect(safeAdditive.items, hasLength(3));
      expect(safeAdditive.reportedTotal, const Money.fromCents(800));
      expect(safeAdditive.hasDiscrepancy, isFalse);
    });

    test(
        'parses real Salamanca Barcelona Catalan receipt fixture (with '
        '1-digit OCR unit price typo 5,65->5,85) to exact 218,55 EUR', () {
      const blocks = [
        RawTextBlock(
          text: 'SALAMANCA',
          boundingBox:
              TextBoundingBox(left: 143, top: 106, right: 329, bottom: 138),
          angle: 0.9,
        ),
        RawTextBlock(
          text: 'Descripció',
          boundingBox:
              TextBoundingBox(left: 67, top: 430, right: 153, bottom: 448),
        ),
        RawTextBlock(
          text: 'Quant Preu Import',
          boundingBox:
              TextBoundingBox(left: 243, top: 432, right: 405, bottom: 448),
          angle: 0.7,
        ),
        RawTextBlock(
          text: 'PAN',
          boundingBox:
              TextBoundingBox(left: 65, top: 479, right: 100, bottom: 493),
        ),
        RawTextBlock(
          text: '10,00 1,95 19,50',
          boundingBox:
              TextBoundingBox(left: 267, top: 481, right: 410, bottom: 496),
        ),
        RawTextBlock(
          text: 'PAELLA DE MARISCo',
          boundingBox:
              TextBoundingBox(left: 64, top: 503, right: 242, bottom: 518),
        ),
        RawTextBlock(
          text: '8,00 17,95 143,60',
          boundingBox:
              TextBoundingBox(left: 267, top: 504, right: 415, bottom: 519),
        ),
        RawTextBlock(
          text: 'PULPO FERA',
          boundingBox:
              TextBoundingBox(left: 63, top: 524, right: 174, bottom: 542),
          angle: 0.5,
        ),
        RawTextBlock(
          text: '1,00 19,90 19,90',
          boundingBox:
              TextBoundingBox(left: 268, top: 527, right: 412, bottom: 543),
        ),
        RawTextBlock(
          text: 'AGUA LITRO',
          boundingBox:
              TextBoundingBox(left: 63, top: 552, right: 170, bottom: 566),
        ),
        RawTextBlock(
          text: '2,00',
          boundingBox:
              TextBoundingBox(left: 267, top: 551, right: 299, bottom: 567),
        ),
        RawTextBlock(
          text: '2,65 5,30',
          boundingBox:
              TextBoundingBox(left: 326, top: 551, right: 412, bottom: 566),
        ),
        RawTextBlock(
          text: 'CERVEZA 300',
          boundingBox:
              TextBoundingBox(left: 63, top: 574, right: 174, bottom: 590),
          angle: -1.5,
        ),
        RawTextBlock(
          text: '2,00',
          boundingBox:
              TextBoundingBox(left: 267, top: 575, right: 299, bottom: 590),
        ),
        RawTextBlock(
          text: '2,55 5,10',
          boundingBox:
              TextBoundingBox(left: 326, top: 575, right: 411, bottom: 590),
        ),
        RawTextBlock(
          text: 'CERVEZA 500',
          boundingBox:
              TextBoundingBox(left: 62, top: 599, right: 174, bottom: 615),
          angle: -0.5,
        ),
        RawTextBlock(
          text: '4,00',
          boundingBox:
              TextBoundingBox(left: 267, top: 599, right: 299, bottom: 614),
        ),
        RawTextBlock(
          text: '5,85 22,60',
          boundingBox:
              TextBoundingBox(left: 327, top: 599, right: 415, bottom: 614),
        ),
        RawTextBlock(
          text: 'COCA COLA',
          boundingBox:
              TextBoundingBox(left: 62, top: 623, right: 162, bottom: 639),
          angle: -1.1,
        ),
        RawTextBlock(
          text: '1,00 2,55 2,55',
          boundingBox:
              TextBoundingBox(left: 268, top: 622, right: 414, bottom: 638),
        ),
        RawTextBlock(
          text: 'Base Imp',
          boundingBox:
              TextBoundingBox(left: 151, top: 669, right: 223, bottom: 686),
        ),
        RawTextBlock(
          text: '%NA',
          boundingBox:
              TextBoundingBox(left: 254, top: 668, right: 293, bottom: 683),
        ),
        RawTextBlock(
          text: 'VA',
          boundingBox:
              TextBoundingBox(left: 341, top: 668, right: 366, bottom: 682),
        ),
        RawTextBlock(
          text: '198,68',
          boundingBox:
              TextBoundingBox(left: 152, top: 695, right: 204, bottom: 711),
        ),
        RawTextBlock(
          text: '10,00',
          boundingBox:
              TextBoundingBox(left: 256, top: 693, right: 296, bottom: 709),
        ),
        RawTextBlock(
          text: '19,87',
          boundingBox:
              TextBoundingBox(left: 342, top: 693, right: 382, bottom: 710),
        ),
        RawTextBlock(
          text: 'Total: 218.55',
          boundingBox:
              TextBoundingBox(left: 242, top: 735, right: 397, bottom: 756),
        ),
      ];

      final receipt = parser.parse(blocks).valueOrNull!;
      expect(receipt.merchantName, 'SALAMANCA');
      expect(receipt.items, hasLength(7));
      expect(receipt.items[5].name, 'CERVEZA 500');
      expect(receipt.items[5].quantity, 4);
      expect(receipt.items[5].totalPrice, const Money.fromCents(2260));
      expect(receipt.reportedTotal, const Money.fromCents(21855));
      expect(receipt.hasDiscrepancy, isFalse);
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
