import 'dart:math' as math;

import 'package:amitas/features/receipt_scanner/data/preprocessing/receipt_image_preprocessor.dart';
import 'package:amitas/features/receipt_scanner/domain/entities/raw_text_block.dart';
import 'package:amitas/features/receipt_scanner/domain/entities/text_bounding_box.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

/// Low-level on-device OCR data source backed by Google ML Kit Text
/// Recognition + offline thermal-receipt image preprocessing.
///
/// Key accuracy improvements:
/// - Runs dual-pass recognition (Pass 1: illumination-normalized + sharpened
///   receipt image; Pass 2: EXIF-baked upright original) so the domain layer
///   can pick whichever pass matches the receipt's printed `TOTAL` best.
/// - Derives true text height and skew angle from ML Kit's 4 `cornerPoints`
///   rather than relying on axis-aligned `boundingBox` height (which inflates
///   dramatically on tilted wide lines).
/// - Splits any ML Kit line whose `elements` jump vertically across rows.
final class MlKitOcrDataSource {
  /// Creates an [MlKitOcrDataSource] with optional injectable recognizer and
  /// preprocessor.
  MlKitOcrDataSource({
    TextRecognizer? textRecognizer,
    ReceiptImagePreprocessor? preprocessor,
  })  : _textRecognizer = textRecognizer ?? TextRecognizer(),
        _preprocessor = preprocessor ?? const ReceiptImagePreprocessor();

  final TextRecognizer _textRecognizer;
  final ReceiptImagePreprocessor _preprocessor;

  /// Runs single-pass local ML Kit recognition directly on [imagePath].
  Future<List<RawTextBlock>> recognizeTextLines(String imagePath) async {
    final inputImage = InputImage.fromFilePath(imagePath);
    final recognizedText = await _textRecognizer.processImage(inputImage);
    return _extractBlocks(recognizedText);
  }

  /// Preprocesses [imagePath] off the UI thread and returns dual-pass
  /// [RawTextBlock] candidate sets:
  /// 1. Illumination-normalized & contrast-enhanced receipt image.
  /// 2. EXIF-baked upright original image.
  ///
  /// Falls back cleanly to direct single-pass OCR on [imagePath] if image
  /// decoding fails.
  Future<List<List<RawTextBlock>>> recognizeTextLineCandidates(
    String imagePath,
  ) async {
    final prepared = await _preprocessor.preprocess(imagePath);
    if (prepared == null) {
      final direct = await recognizeTextLines(imagePath);
      return direct.isEmpty ? const [] : [direct];
    }

    try {
      final candidates = <List<RawTextBlock>>[];

      final enhancedBlocks = await recognizeTextLines(prepared.enhancedPath);
      if (enhancedBlocks.isNotEmpty) {
        candidates.add(enhancedBlocks);
      }

      final originalBlocks =
          await recognizeTextLines(prepared.uprightOriginalPath);
      if (originalBlocks.isNotEmpty) {
        candidates.add(originalBlocks);
      }

      return candidates;
    } finally {
      await prepared.cleanup();
    }
  }

  List<RawTextBlock> _extractBlocks(RecognizedText recognizedText) {
    final blocks = <RawTextBlock>[];
    for (final textBlock in recognizedText.blocks) {
      for (final line in textBlock.lines) {
        final text = line.text.trim();
        if (text.isEmpty) continue;

        final lineGeometry = _geometryFromCornerPoints(
          line.cornerPoints,
          fallbackLeft: line.boundingBox.left,
          fallbackTop: line.boundingBox.top,
          fallbackRight: line.boundingBox.right,
          fallbackBottom: line.boundingBox.bottom,
          fallbackAngle: line.angle ?? 0,
        );

        // Guard against ML Kit merging two vertically offset elements into a
        // single line on dense tilted receipts.
        final splitSegments = _splitMisalignedElements(
          line.elements,
          lineHeight: lineGeometry.box.height,
          lineAngle: lineGeometry.angle,
          lineConfidence: line.confidence,
        );
        if (splitSegments != null) {
          blocks.addAll(splitSegments);
          continue;
        }

        blocks.add(
          RawTextBlock(
            text: text,
            boundingBox: lineGeometry.box,
            angle: lineGeometry.angle,
            confidence: line.confidence,
          ),
        );
      }
    }
    return blocks;
  }

  ({TextBoundingBox box, double angle}) _geometryFromCornerPoints(
    List<math.Point<int>> corners, {
    required double fallbackLeft,
    required double fallbackTop,
    required double fallbackRight,
    required double fallbackBottom,
    required double fallbackAngle,
  }) {
    if (corners.length != 4) {
      return (
        box: TextBoundingBox(
          left: fallbackLeft,
          top: fallbackTop,
          right: fallbackRight,
          bottom: fallbackBottom,
        ),
        angle: fallbackAngle,
      );
    }

    final p0 = corners[0];
    final p1 = corners[1];
    final p2 = corners[2];
    final p3 = corners[3];

    final topDx = (p1.x - p0.x).toDouble();
    final topDy = (p1.y - p0.y).toDouble();
    final widthTop = math.sqrt(topDx * topDx + topDy * topDy);

    final leftDx = (p3.x - p0.x).toDouble();
    final leftDy = (p3.y - p0.y).toDouble();
    final heightLeft = math.sqrt(leftDx * leftDx + leftDy * leftDy);

    final rightDx = (p2.x - p1.x).toDouble();
    final rightDy = (p2.y - p1.y).toDouble();
    final heightRight = math.sqrt(rightDx * rightDx + rightDy * rightDy);

    final trueHeight = (heightLeft + heightRight) / 2.0;
    final trueWidth = widthTop;

    if (trueWidth < 2 || trueHeight < 2) {
      return (
        box: TextBoundingBox(
          left: fallbackLeft,
          top: fallbackTop,
          right: fallbackRight,
          bottom: fallbackBottom,
        ),
        angle: fallbackAngle,
      );
    }

    final cx = (p0.x + p1.x + p2.x + p3.x) / 4.0;
    final cy = (p0.y + p1.y + p2.y + p3.y) / 4.0;
    final computedAngle = math.atan2(topDy, topDx) * 180.0 / math.pi;
    final angle =
        computedAngle.abs() < 45.0 ? computedAngle : fallbackAngle;

    // Store true uninflated width & height around the quad center so tilted
    // wide lines never bloat `medianHeight` or falsely overlap adjacent rows.
    return (
      box: TextBoundingBox(
        left: cx - (trueWidth / 2.0),
        top: cy - (trueHeight / 2.0),
        right: cx + (trueWidth / 2.0),
        bottom: cy + (trueHeight / 2.0),
      ),
      angle: angle,
    );
  }

  /// Splits a `TextLine` into two or more `RawTextBlock`s only when adjacent
  /// `elements` exhibit an anomalous vertical jump (indicating ML Kit bridged
  /// two neighboring receipt rows).
  List<RawTextBlock>? _splitMisalignedElements(
    List<TextElement> elements, {
    required double lineHeight,
    required double lineAngle,
    required double? lineConfidence,
  }) {
    if (elements.length < 2 || lineHeight <= 0) return null;

    final rad = -lineAngle * math.pi / 180.0;
    final cosA = math.cos(rad);
    final sinA = math.sin(rad);

    double rotatedY(TextElement el) {
      final r = el.boundingBox;
      final cx = (r.left + r.right) / 2.0;
      final cy = (r.top + r.bottom) / 2.0;
      return cx * sinA + cy * cosA;
    }

    final groups = <List<TextElement>>[
      [elements.first],
    ];
    var didSplit = false;

    for (var i = 1; i < elements.length; i++) {
      final prev = groups.last.last;
      final curr = elements[i];
      final dy = (rotatedY(curr) - rotatedY(prev)).abs();
      if (dy > lineHeight * 0.85) {
        groups.add([curr]);
        didSplit = true;
      } else {
        groups.last.add(curr);
      }
    }

    if (!didSplit) return null;

    final segments = <RawTextBlock>[];
    for (final group in groups) {
      final joined = group
          .map((e) => e.text.trim())
          .where((t) => t.isNotEmpty)
          .join(' ');
      if (joined.isEmpty) continue;
      var minL = double.infinity;
      var minT = double.infinity;
      var maxR = double.negativeInfinity;
      var maxB = double.negativeInfinity;
      for (final el in group) {
        final r = el.boundingBox;
        if (r.left < minL) minL = r.left;
        if (r.top < minT) minT = r.top;
        if (r.right > maxR) maxR = r.right;
        if (r.bottom > maxB) maxB = r.bottom;
      }
      segments.add(
        RawTextBlock(
          text: joined,
          boundingBox: TextBoundingBox(
            left: minL,
            top: minT,
            right: maxR,
            bottom: maxB,
          ),
          angle: lineAngle,
          confidence: lineConfidence,
        ),
      );
    }
    return segments.isEmpty ? null : segments;
  }

  /// Releases native ML Kit recognizer resources.
  Future<void> close() => _textRecognizer.close();
}
