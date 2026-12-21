import 'package:amitas/core/error/failure.dart';
import 'package:amitas/core/result/result.dart';
import 'package:amitas/features/receipt_scanner/domain/entities/raw_text_block.dart';

/// Repository contract (Repository + Adapter Pattern) for local on-device OCR
/// text extraction from a receipt image file.
abstract interface class OcrRepository {
  /// Runs on-device OCR on the image located at [imagePath] and returns the
  /// primary recognized [RawTextBlock] fragments with bounding boxes.
  Future<Result<List<RawTextBlock>, Failure>> extractTextBlocks(
    String imagePath,
  );

  /// Runs one or more offline OCR passes (e.g., contrast-enhanced thermal
  /// pass + upright original pass) and returns all non-empty candidate block
  /// sets so the domain layer can pick the highest-confidence parse.
  Future<Result<List<List<RawTextBlock>>, Failure>> extractCandidateBlockSets(
    String imagePath,
  );

  /// Releases any native OCR resources held by the underlying implementation.
  Future<void> dispose();
}
