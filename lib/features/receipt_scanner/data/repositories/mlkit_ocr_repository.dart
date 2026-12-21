import 'package:amitas/core/error/failure.dart';
import 'package:amitas/core/result/result.dart';
import 'package:amitas/features/receipt_scanner/data/datasources/mlkit_ocr_data_source.dart';
import 'package:amitas/features/receipt_scanner/domain/entities/raw_text_block.dart';
import 'package:amitas/features/receipt_scanner/domain/repositories/ocr_repository.dart';

/// Concrete [OcrRepository] adapter delegating on-device recognition to
/// [MlKitOcrDataSource] (with dual-pass receipt preprocessing) and translating
/// infrastructure errors into typed [OcrFailure] values.
final class MlKitOcrRepository implements OcrRepository {
  /// Creates an [MlKitOcrRepository].
  const MlKitOcrRepository(this._dataSource);

  final MlKitOcrDataSource _dataSource;

  @override
  Future<Result<List<RawTextBlock>, Failure>> extractTextBlocks(
    String imagePath,
  ) async {
    final candidatesResult = await extractCandidateBlockSets(imagePath);
    return candidatesResult.map((candidates) => candidates.first);
  }

  @override
  Future<Result<List<List<RawTextBlock>>, Failure>> extractCandidateBlockSets(
    String imagePath,
  ) async {
    try {
      final candidates =
          await _dataSource.recognizeTextLineCandidates(imagePath);
      if (candidates.isEmpty) {
        return const Err(
          OcrFailure(
            message: 'No se pudo detectar texto en la imagen del ticket.',
            code: 'ocr_no_text_detected',
          ),
        );
      }
      return Success(candidates);
    } on Exception catch (error) {
      return Err(
        OcrFailure(
          message: 'Error al procesar el ticket con el motor OCR local.',
          code: 'ocr_processing_failed',
          cause: error,
        ),
      );
    }
  }

  @override
  Future<void> dispose() => _dataSource.close();
}
