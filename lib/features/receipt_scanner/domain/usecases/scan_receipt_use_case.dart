import 'package:amitas/core/error/failure.dart';
import 'package:amitas/core/money/money.dart';
import 'package:amitas/core/result/result.dart';
import 'package:amitas/features/receipt_scanner/domain/entities/parsed_receipt.dart';
import 'package:amitas/features/receipt_scanner/domain/repositories/ocr_repository.dart';
import 'package:amitas/features/receipt_scanner/domain/strategies/receipt_parser_strategy.dart';
import 'package:amitas/features/receipt_scanner/domain/strategies/spanish_receipt_parser_strategy.dart';

/// Orchestrates local multi-pass OCR text extraction via [OcrRepository] and
/// coordinate parsing via [ReceiptParserStrategy], returning the highest-
/// confidence [ParsedReceipt] wrapped in a [Result] without throwing.
final class ScanReceiptUseCase {
  /// Creates a [ScanReceiptUseCase].
  const ScanReceiptUseCase({
    required OcrRepository ocrRepository,
    ReceiptParserStrategy parserStrategy = const SpanishReceiptParserStrategy(),
  })  : _ocrRepository = ocrRepository,
        _parserStrategy = parserStrategy;

  final OcrRepository _ocrRepository;
  final ReceiptParserStrategy _parserStrategy;

  /// Scans the image at [imagePath], evaluates every OCR pass returned by the
  /// repository (e.g. contrast-enhanced + upright original), and picks the
  /// parse that reconciles best with the printed receipt total.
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

    final strategy = parserStrategy ?? _parserStrategy;
    final candidatesResult =
        await _ocrRepository.extractCandidateBlockSets(imagePath);

    return candidatesResult.flatMap((candidateSets) {
      if (candidateSets.isEmpty) {
        return const Err(
          OcrFailure(
            message: 'No se ha detectado texto legible en el ticket.',
            code: 'ocr_empty_receipt',
          ),
        );
      }

      ParsedReceipt? bestReceipt;
      var bestScore = -1 << 30;
      Failure? lastFailure;

      for (final blocks in candidateSets) {
        final parsed = strategy.parse(blocks, currencyCode: currencyCode);
        switch (parsed) {
          case Success(:final value):
            final score = _scoreReceipt(value);
            if (bestReceipt == null || score > bestScore) {
              bestReceipt = value;
              bestScore = score;
            }
          case Err(:final failure):
            lastFailure ??= failure;
        }
      }

      if (bestReceipt != null) {
        return Success(bestReceipt);
      }
      return Err(
        lastFailure ??
            const OcrFailure(
              message: 'No se encontraron artículos con precio en el ticket.',
              code: 'ocr_no_items_found',
            ),
      );
    });
  }

  /// Pure-Dart heuristic scoring how clean and self-consistent a parsed
  /// receipt is across dual-pass OCR candidates.
  static int _scoreReceipt(ParsedReceipt receipt) {
    var score = receipt.items.length * 45;

    if (receipt.merchantName != null) {
      score += 15;
    }

    final reported = receipt.reportedTotal;
    if (reported != null && reported.isPositive) {
      score += 50;
      final diff = receipt.totalDiscrepancy;
      if (diff != null) {
        final absDiff = diff.abs.cents;
        if (absDiff == 0) {
          // Exact cent-for-cent reconciliation with printed TOTAL!
          score += 1200;
        } else {
          final ratioPct = (absDiff * 100) ~/ reported.cents;
          if (ratioPct <= 5) {
            score += 350 - (ratioPct * 40);
          } else if (ratioPct <= 25) {
            score += 100 - (ratioPct * 4);
          } else {
            score -= 200;
          }
        }
      }
    }

    // Penalize suspicious single-character or non-alphabetic garbage item names
    // and reward realistic item prices.
    for (final item in receipt.items) {
      if (item.name.length >= 3) score += 10;
      if (item.totalPrice.cents > 0 && item.totalPrice.cents < 100000) {
        score += 10;
      } else {
        score -= 40;
      }
    }

    return score;
  }
}
