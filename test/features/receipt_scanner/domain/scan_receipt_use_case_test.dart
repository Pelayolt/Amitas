import 'package:amitas/core/error/failure.dart';
import 'package:amitas/core/money/money.dart';
import 'package:amitas/features/bill_splitter/domain/entities/participant.dart';
import 'package:amitas/features/bill_splitter/domain/strategies/equal_split_strategy.dart';
import 'package:amitas/features/bill_splitter/domain/usecases/calculate_bill_split_use_case.dart';
import 'package:amitas/features/receipt_scanner/data/repositories/fake_ocr_repository.dart';
import 'package:amitas/features/receipt_scanner/domain/usecases/scan_receipt_use_case.dart';
import 'package:test/test.dart';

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
  });
}
