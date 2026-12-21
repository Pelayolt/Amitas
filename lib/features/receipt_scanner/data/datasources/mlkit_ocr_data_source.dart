import 'package:amitas/features/receipt_scanner/domain/entities/raw_text_block.dart';
import 'package:amitas/features/receipt_scanner/domain/entities/text_bounding_box.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

/// Low-level on-device OCR data source backed by Google ML Kit Text
/// Recognition.
///
/// Extracts individual [TextLine]s (rather than multi-line [TextBlock]s) so
/// left/right receipt columns preserve granular Y coordinates for row
/// clustering in the domain parser.
final class MlKitOcrDataSource {
  /// Creates an [MlKitOcrDataSource] with an optional injectable
  /// [TextRecognizer].
  MlKitOcrDataSource({TextRecognizer? textRecognizer})
      : _textRecognizer = textRecognizer ??
            TextRecognizer();

  final TextRecognizer _textRecognizer;

  /// Processes the receipt image located at [imagePath] completely offline
  /// and maps each recognized ML Kit [TextLine] to a domain [RawTextBlock].
  Future<List<RawTextBlock>> recognizeTextLines(String imagePath) async {
    final inputImage = InputImage.fromFilePath(imagePath);
    final recognizedText = await _textRecognizer.processImage(inputImage);

    final blocks = <RawTextBlock>[];
    for (final textBlock in recognizedText.blocks) {
      for (final line in textBlock.lines) {
        final text = line.text.trim();
        if (text.isEmpty) continue;
        final rect = line.boundingBox;
        blocks.add(
          RawTextBlock(
            text: text,
            boundingBox: TextBoundingBox(
              left: rect.left,
              top: rect.top,
              right: rect.right,
              bottom: rect.bottom,
            ),
            angle: line.angle ?? 0,
            confidence: line.confidence,
          ),
        );
      }
    }

    return blocks;
  }

  /// Releases native ML Kit recognizer resources.
  Future<void> close() => _textRecognizer.close();
}
