import 'package:amitas/core/error/failure.dart';
import 'package:amitas/core/result/result.dart';
import 'package:amitas/features/receipt_scanner/domain/entities/raw_text_block.dart';
import 'package:amitas/features/receipt_scanner/domain/entities/text_bounding_box.dart';
import 'package:amitas/features/receipt_scanner/domain/repositories/ocr_repository.dart';

/// Named preset Spanish receipt fixtures bundled with [FakeOcrRepository] for
/// emulator development and automated testing without a physical camera.
enum FakeReceiptPreset {
  /// Classic Galician tapas bar ticket with split columns, IVA breakdown,
  /// grouped beers (`4 CAÑA`), and a brand year (`1906 RESERVA`).
  galicianPulperia,

  /// 4-column TPV restaurant ticket (`CANT | DESCRIPCIÓN | P.UNIT | IMPORTE`)
  /// with decimal quantities (`2,00`) and a negative TheFork discount line.
  tpvWithDiscount,

  /// Spanish supermarket ticket featuring two-line multi-packs (`6 x 0,65`),
  /// weighted deli items (`0,250 kg`), tax markers (`A`/`B`), and IVA table.
  supermarketTicket,
}

/// Pure Dart injectable [OcrRepository] fake for developing and testing on
/// emulators or headless CI without camera hardware or ML Kit native bindings.
final class FakeOcrRepository implements OcrRepository {
  /// Creates a [FakeOcrRepository] returning either [customBlocks],
  /// [simulatedFailure], or the chosen [preset] fixture.
  const FakeOcrRepository({
    this.preset = FakeReceiptPreset.galicianPulperia,
    this.customBlocks,
    this.simulatedFailure,
    this.simulatedDelay = Duration.zero,
  });

  /// Preset Spanish receipt fixture used when [customBlocks] is `null`.
  final FakeReceiptPreset preset;

  /// Optional custom raw blocks overriding [preset].
  final List<RawTextBlock>? customBlocks;

  /// Optional failure returned immediately to test error handling paths.
  final Failure? simulatedFailure;

  /// Optional artificial latency to simulate on-device OCR processing in UI.
  final Duration simulatedDelay;

  @override
  Future<Result<List<RawTextBlock>, Failure>> extractTextBlocks(
    String imagePath,
  ) async {
    if (simulatedDelay > Duration.zero) {
      await Future<void>.delayed(simulatedDelay);
    }

    final failure = simulatedFailure;
    if (failure != null) {
      return Err(failure);
    }

    final blocks = customBlocks ?? blocksForPreset(preset);
    return Success(blocks);
  }

  @override
  Future<Result<List<List<RawTextBlock>>, Failure>> extractCandidateBlockSets(
    String imagePath,
  ) async {
    final result = await extractTextBlocks(imagePath);
    return result.map((blocks) => [blocks]);
  }

  @override
  Future<void> dispose() async {}

  /// Returns realistic coordinate-tagged [RawTextBlock]s for [preset].
  static List<RawTextBlock> blocksForPreset(FakeReceiptPreset preset) {
    return switch (preset) {
      FakeReceiptPreset.galicianPulperia => _galicianPulperiaBlocks,
      FakeReceiptPreset.tpvWithDiscount => _tpvWithDiscountBlocks,
      FakeReceiptPreset.supermarketTicket => _supermarketBlocks,
    };
  }

  static const List<RawTextBlock> _galicianPulperiaBlocks = [
    RawTextBlock(
      text: 'PULPERIA O FARO',
      boundingBox: TextBoundingBox.fromLTWH(160, 40, 360, 42),
    ),
    RawTextBlock(
      text: 'C/ Real 14, 15003 A Coruña',
      boundingBox: TextBoundingBox.fromLTWH(150, 92, 380, 26),
    ),
    RawTextBlock(
      text: 'NIF: B15123456  TEL: 981223344',
      boundingBox: TextBoundingBox.fromLTWH(130, 124, 420, 26),
    ),
    RawTextBlock(
      text: 'FACTURA SIMPLIFICADA N. 2026/0412',
      boundingBox: TextBoundingBox.fromLTWH(110, 156, 460, 26),
    ),
    RawTextBlock(
      text: 'FECHA: 21/12/2026 14:45  MESA 7',
      boundingBox: TextBoundingBox.fromLTWH(110, 188, 460, 26),
    ),
    RawTextBlock(
      text: '----------------------------------------',
      boundingBox: TextBoundingBox.fromLTWH(40, 220, 620, 18),
    ),
    RawTextBlock(
      text: 'UD  CONCEPTO',
      boundingBox: TextBoundingBox.fromLTWH(40, 246, 260, 28),
    ),
    RawTextBlock(
      text: 'IMPORTE',
      boundingBox: TextBoundingBox.fromLTWH(540, 246, 120, 28),
    ),
    // Row 1: slightly shifted Y between left and right columns
    RawTextBlock(
      text: '1 PULPO A FEIRA',
      boundingBox: TextBoundingBox.fromLTWH(40, 290, 310, 30),
    ),
    RawTextBlock(
      text: '19,50',
      boundingBox: TextBoundingBox.fromLTWH(565, 294, 95, 30),
    ),
    // Row 2: grouped drinks
    RawTextBlock(
      text: '4 CAÑA ESTRELLA',
      boundingBox: TextBoundingBox.fromLTWH(40, 334, 320, 30),
    ),
    RawTextBlock(
      text: '10,00',
      boundingBox: TextBoundingBox.fromLTWH(565, 336, 95, 30),
    ),
    // Row 3: brand year `1906` preceded by quantity `2`
    RawTextBlock(
      text: '2 1906 RESERVA',
      boundingBox: TextBoundingBox.fromLTWH(40, 378, 300, 30),
    ),
    RawTextBlock(
      text: '6,40',
      boundingBox: TextBoundingBox.fromLTWH(580, 380, 80, 30),
    ),
    // Row 4: volume inside name (`1,5L`)
    RawTextBlock(
      text: '1 AGUA MINERAL 1,5L',
      boundingBox: TextBoundingBox.fromLTWH(40, 422, 360, 30),
    ),
    RawTextBlock(
      text: '2,20',
      boundingBox: TextBoundingBox.fromLTWH(580, 424, 80, 30),
    ),
    // Row 5: bread
    RawTextBlock(
      text: '1 PAN Y SERVICIO',
      boundingBox: TextBoundingBox.fromLTWH(40, 466, 310, 30),
    ),
    RawTextBlock(
      text: '1,50',
      boundingBox: TextBoundingBox.fromLTWH(580, 468, 80, 30),
    ),
    RawTextBlock(
      text: '----------------------------------------',
      boundingBox: TextBoundingBox.fromLTWH(40, 506, 620, 18),
    ),
    RawTextBlock(
      text: 'BASE IMPONIBLE 10%',
      boundingBox: TextBoundingBox.fromLTWH(40, 534, 320, 26),
    ),
    RawTextBlock(
      text: '36,00',
      boundingBox: TextBoundingBox.fromLTWH(565, 534, 95, 26),
    ),
    RawTextBlock(
      text: 'IVA 10%',
      boundingBox: TextBoundingBox.fromLTWH(40, 566, 180, 26),
    ),
    RawTextBlock(
      text: '3,60',
      boundingBox: TextBoundingBox.fromLTWH(580, 566, 80, 26),
    ),
    RawTextBlock(
      text: 'TOTAL A PAGAR',
      boundingBox: TextBoundingBox.fromLTWH(40, 610, 280, 38),
    ),
    RawTextBlock(
      text: '39,60 €',
      boundingBox: TextBoundingBox.fromLTWH(520, 612, 140, 38),
    ),
    RawTextBlock(
      text: 'TARJETA VISA',
      boundingBox: TextBoundingBox.fromLTWH(40, 664, 240, 26),
    ),
    RawTextBlock(
      text: '39,60 €',
      boundingBox: TextBoundingBox.fromLTWH(540, 664, 120, 26),
    ),
    RawTextBlock(
      text: 'IVA INCLUIDO - GRACIAS POR SU VISITA',
      boundingBox: TextBoundingBox.fromLTWH(100, 706, 480, 26),
    ),
  ];

  static const List<RawTextBlock> _tpvWithDiscountBlocks = [
    RawTextBlock(
      text: 'BRASERIA LA ESTRELLA',
      boundingBox: TextBoundingBox.fromLTWH(140, 30, 400, 40),
    ),
    RawTextBlock(
      text: 'CANT.  DESCRIPCION',
      boundingBox: TextBoundingBox.fromLTWH(30, 110, 310, 28),
    ),
    RawTextBlock(
      text: 'P.UNIT   IMPORTE',
      boundingBox: TextBoundingBox.fromLTWH(420, 110, 240, 28),
    ),
    RawTextBlock(
      text: '1,00',
      boundingBox: TextBoundingBox.fromLTWH(30, 155, 65, 30),
    ),
    RawTextBlock(
      text: 'ENTRECOT VACA GALLEGA',
      boundingBox: TextBoundingBox.fromLTWH(110, 155, 310, 30),
    ),
    RawTextBlock(
      text: '22,00',
      boundingBox: TextBoundingBox.fromLTWH(445, 156, 85, 30),
    ),
    RawTextBlock(
      text: '22,00',
      boundingBox: TextBoundingBox.fromLTWH(565, 157, 95, 30),
    ),
    RawTextBlock(
      text: '2,00',
      boundingBox: TextBoundingBox.fromLTWH(30, 198, 65, 30),
    ),
    RawTextBlock(
      text: 'COPA RIOJA CRIANZA',
      boundingBox: TextBoundingBox.fromLTWH(110, 198, 290, 30),
    ),
    RawTextBlock(
      text: '3,50',
      boundingBox: TextBoundingBox.fromLTWH(455, 199, 75, 30),
    ),
    RawTextBlock(
      text: '7,00',
      boundingBox: TextBoundingBox.fromLTWH(575, 200, 85, 30),
    ),
    RawTextBlock(
      text: '3,00',
      boundingBox: TextBoundingBox.fromLTWH(30, 241, 65, 30),
    ),
    RawTextBlock(
      text: 'CROQUETAS JAMON',
      boundingBox: TextBoundingBox.fromLTWH(110, 241, 280, 30),
    ),
    RawTextBlock(
      text: '2,00',
      boundingBox: TextBoundingBox.fromLTWH(455, 242, 75, 30),
    ),
    RawTextBlock(
      text: '6,00',
      boundingBox: TextBoundingBox.fromLTWH(575, 243, 85, 30),
    ),
    RawTextBlock(
      text: 'DTO. THEFORK 10%',
      boundingBox: TextBoundingBox.fromLTWH(30, 290, 320, 30),
    ),
    RawTextBlock(
      text: '-3,50',
      boundingBox: TextBoundingBox.fromLTWH(565, 291, 95, 30),
    ),
    RawTextBlock(
      text: 'SUBTOTAL',
      boundingBox: TextBoundingBox.fromLTWH(30, 336, 180, 28),
    ),
    RawTextBlock(
      text: '35,00',
      boundingBox: TextBoundingBox.fromLTWH(565, 336, 95, 28),
    ),
    RawTextBlock(
      text: 'TOTAL',
      boundingBox: TextBoundingBox.fromLTWH(30, 380, 150, 38),
    ),
    RawTextBlock(
      text: '31,50',
      boundingBox: TextBoundingBox.fromLTWH(550, 381, 110, 38),
    ),
  ];

  static const List<RawTextBlock> _supermarketBlocks = [
    RawTextBlock(
      text: 'MERCADONA, S.A.',
      boundingBox: TextBoundingBox.fromLTWH(180, 30, 320, 36),
    ),
    RawTextBlock(
      text: '1 LECHE ENTERA HACENDADO',
      boundingBox: TextBoundingBox.fromLTWH(30, 100, 380, 28),
    ),
    RawTextBlock(
      text: '0,95 A',
      boundingBox: TextBoundingBox.fromLTWH(555, 101, 105, 28),
    ),
    // Two-line multipack
    RawTextBlock(
      text: 'CERVEZA ESPECIAL 33CL',
      boundingBox: TextBoundingBox.fromLTWH(30, 142, 350, 28),
    ),
    RawTextBlock(
      text: '6 x 0,65',
      boundingBox: TextBoundingBox.fromLTWH(90, 178, 160, 28),
    ),
    RawTextBlock(
      text: '3,90 B',
      boundingBox: TextBoundingBox.fromLTWH(555, 179, 105, 28),
    ),
    // Two-line weighted deli item
    RawTextBlock(
      text: 'JAMON SERRANO LONCHAS',
      boundingBox: TextBoundingBox.fromLTWH(30, 220, 360, 28),
    ),
    RawTextBlock(
      text: '0,250 kg x 18,00',
      boundingBox: TextBoundingBox.fromLTWH(90, 256, 260, 28),
    ),
    RawTextBlock(
      text: '4,50 A',
      boundingBox: TextBoundingBox.fromLTWH(555, 257, 105, 28),
    ),
    RawTextBlock(
      text: 'TOTAL (€)',
      boundingBox: TextBoundingBox.fromLTWH(30, 310, 180, 36),
    ),
    RawTextBlock(
      text: '9,35',
      boundingBox: TextBoundingBox.fromLTWH(560, 311, 100, 36),
    ),
    RawTextBlock(
      text: 'TIPO   BASE   CUOTA',
      boundingBox: TextBoundingBox.fromLTWH(30, 365, 360, 24),
    ),
    RawTextBlock(
      text: '4%   0,91   0,04',
      boundingBox: TextBoundingBox.fromLTWH(30, 396, 360, 24),
    ),
    RawTextBlock(
      text: '10%   4,09   0,41',
      boundingBox: TextBoundingBox.fromLTWH(30, 426, 360, 24),
    ),
    RawTextBlock(
      text: '21%   3,22   0,68',
      boundingBox: TextBoundingBox.fromLTWH(30, 456, 360, 24),
    ),
    RawTextBlock(
      text: 'ENTREGADO',
      boundingBox: TextBoundingBox.fromLTWH(30, 496, 180, 26),
    ),
    RawTextBlock(
      text: '10,00',
      boundingBox: TextBoundingBox.fromLTWH(560, 496, 100, 26),
    ),
    RawTextBlock(
      text: 'CAMBIO',
      boundingBox: TextBoundingBox.fromLTWH(30, 528, 160, 26),
    ),
    RawTextBlock(
      text: '0,65',
      boundingBox: TextBoundingBox.fromLTWH(575, 528, 85, 26),
    ),
  ];
}
