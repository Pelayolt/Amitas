import 'package:amitas/core/error/failure.dart';
import 'package:amitas/core/money/money.dart';
import 'package:amitas/core/result/result.dart';
import 'package:amitas/features/bill_splitter/domain/entities/participant.dart';
import 'package:amitas/features/bill_splitter/domain/strategies/equal_split_strategy.dart';
import 'package:amitas/features/bill_splitter/domain/usecases/calculate_bill_split_use_case.dart';
import 'package:amitas/features/receipt_scanner/data/repositories/fake_ocr_repository.dart';
import 'package:amitas/features/receipt_scanner/domain/entities/raw_text_block.dart';
import 'package:amitas/features/receipt_scanner/domain/entities/text_bounding_box.dart';
import 'package:amitas/features/receipt_scanner/domain/repositories/ocr_repository.dart';
import 'package:amitas/features/receipt_scanner/domain/usecases/scan_receipt_use_case.dart';
import 'package:test/test.dart';

final class _MultiPassFakeOcrRepo implements OcrRepository {
  const _MultiPassFakeOcrRepo(this.passes);

  final List<List<RawTextBlock>> passes;

  @override
  Future<Result<List<RawTextBlock>, Failure>> extractTextBlocks(
    String imagePath,
  ) async =>
      Success(passes.first);

  @override
  Future<Result<List<List<RawTextBlock>>, Failure>> extractCandidateBlockSets(
    String imagePath,
  ) async =>
      Success(passes);

  @override
  Future<void> dispose() async {}
}

void main() {
  group('ScanReceiptUseCase + FakeOcrRepository end-to-end', () {
    test('scans preset receipt and flows seamlessly into BillSplitSummary',
        () async {
      const fakeRepo = FakeOcrRepository(
        preset: FakeReceiptPreset.tpvWithDiscount,
      );
      const scanUseCase = ScanReceiptUseCase(ocrRepository: fakeRepo);
      const splitUseCase = CalculateBillSplitUseCase();

      final scanResult = await scanUseCase('fake://tpv_ticket.jpg');
      expect(scanResult.isSuccess, isTrue);

      final receipt = scanResult.valueOrNull!;
      final bill = receipt.toBill(
        id: 'bill_from_ocr',
        createdAt: DateTime.utc(2026, 12, 21, 16),
      ).copyWith(
        participants: const [
          Participant(id: 'p_1', name: 'Ana', colorIndex: 0, isHost: true),
          Participant(id: 'p_2', name: 'Brais', colorIndex: 1),
          Participant(id: 'p_3', name: 'Carlos', colorIndex: 2),
        ],
      );

      expect(bill.title, 'BRASERIA LA ESTRELLA');
      expect(bill.items, hasLength(3));
      expect(bill.discount, isNotNull);

      final summary = splitUseCase(
        bill,
        strategy: const EqualSplitStrategy(),
      ).valueOrNull!;

      // 35,00 € items - 3,50 € TheFork discount = 31,50 € / 3 = 10,50 € each.
      expect(summary.grandTotal, const Money.fromCents(3150));
      expect(
        summary.participantShares.map((s) => s.total.cents).toList(),
        [1050, 1050, 1050],
      );
    });

    test('validates empty image path without invoking OCR repository',
        () async {
      const scanUseCase = ScanReceiptUseCase(
        ocrRepository: FakeOcrRepository(),
      );

      final result = await scanUseCase('   ');
      expect(result.failureOrNull, isA<ValidationFailure>());
      expect(result.failureOrNull!.code, 'empty_image_path');
    });

    test('propagates simulated OcrFailure cleanly via Result', () async {
      const simulated = OcrFailure(
        message: 'Imagen demasiado borrosa.',
        code: 'ocr_blurry_image',
      );
      const scanUseCase = ScanReceiptUseCase(
        ocrRepository: FakeOcrRepository(simulatedFailure: simulated),
      );

      final result = await scanUseCase('fake://blurry.jpg');
      expect(result.failureOrNull, simulated);
    });

    test(
        'picks the dual-pass OCR candidate that reconciles exactly with '
        'printed TOTAL', () async {
      // Pass 1 (noisy): misses one item -> discrepancy against TOTAL 15,50
      const noisyPass = [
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
          boundingBox: TextBoundingBox.fromLTWH(40, 160, 120, 34),
        ),
        RawTextBlock(
          text: '15,50',
          boundingBox: TextBoundingBox.fromLTWH(560, 160, 80, 34),
        ),
      ];

      // Pass 2 (clean): captures both items -> exact match 15,50 == 15,50!
      const cleanPass = [
        RawTextBlock(
          text: '1 TORTILLA',
          boundingBox: TextBoundingBox.fromLTWH(40, 80, 200, 28),
        ),
        RawTextBlock(
          text: '12,00',
          boundingBox: TextBoundingBox.fromLTWH(560, 80, 80, 28),
        ),
        RawTextBlock(
          text: '1 CAÑA',
          boundingBox: TextBoundingBox.fromLTWH(40, 118, 160, 28),
        ),
        RawTextBlock(
          text: '3,50',
          boundingBox: TextBoundingBox.fromLTWH(560, 118, 80, 28),
        ),
        RawTextBlock(
          text: 'TOTAL',
          boundingBox: TextBoundingBox.fromLTWH(40, 160, 120, 34),
        ),
        RawTextBlock(
          text: '15,50',
          boundingBox: TextBoundingBox.fromLTWH(560, 160, 80, 34),
        ),
      ];

      const scanUseCase = ScanReceiptUseCase(
        ocrRepository: _MultiPassFakeOcrRepo([noisyPass, cleanPass]),
      );

      final result = await scanUseCase('fake://dual_pass.jpg');
      expect(result.isSuccess, isTrue);
      final receipt = result.valueOrNull!;
      expect(receipt.items, hasLength(2));
      expect(receipt.hasDiscrepancy, isFalse);
      expect(receipt.reportedTotal, const Money.fromCents(1550));
    });
  });
}
