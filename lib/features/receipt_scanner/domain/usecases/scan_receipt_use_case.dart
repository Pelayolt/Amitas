import 'package:amitas/core/error/failure.dart';
import 'package:amitas/core/money/money.dart';
import 'package:amitas/core/result/result.dart';
import 'package:amitas/features/receipt_scanner/domain/entities/parsed_receipt.dart';
import 'package:amitas/features/receipt_scanner/domain/repositories/ocr_repository.dart';
import 'package:amitas/features/receipt_scanner/domain/strategies/receipt_parser_strategy.dart';
import 'package:amitas/features/receipt_scanner/domain/strategies/spanish_receipt_parser_strategy.dart';

/// Orchestrates local OCR text extraction via [OcrRepository] and coordinate
/// parsing via [ReceiptParserStrategy], returning a [Result] without throwing.
final class ScanReceiptUseCase {
  /// Creates a [ScanReceiptUseCase].
  const ScanReceiptUseCase({
    required OcrRepository ocrRepository,
    ReceiptParserStrategy parserStrategy = const SpanishReceiptParserStrategy(),
  })  : _ocrRepository = ocrRepository,
        _parserStrategy = parserStrategy;

  final OcrRepository _ocrRepository;
  final ReceiptParserStrategy _parserStrategy;

  /// Scans the image at [imagePath] and parses its receipt line items.
  Future<Result<ParsedReceipt, Failure>> call(
    String imagePath, {
    String currencyCode = Money.defaultCurrency,
    ReceiptParserStrategy? parserStrategy,
  }) async {
    if (imagePath.trim().isEmpty) {
      return const Err(
        ValidationFailure(
          message: 'La ruta de la imagen del ticket no puede estar vacía.',
          code: 'empty_image_path',
        ),
      );
    }

    final ocrResult = await _ocrRepository.extractTextBlocks(imagePath);
    return ocrResult.flatMap(
      (blocks) => (parserStrategy ?? _parserStrategy).parse(
        blocks,
        currencyCode: currencyCode,
      ),
    );
  }
}
