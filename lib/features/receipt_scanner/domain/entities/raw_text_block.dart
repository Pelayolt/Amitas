import 'package:amitas/features/receipt_scanner/domain/entities/text_bounding_box.dart';
import 'package:meta/meta.dart';

/// Raw OCR text fragment with its 2D bounding box and optional skew angle.
///
/// Represents a single horizontal text line extracted by an on-device OCR
/// engine (e.g. Google ML Kit `TextLine`) before coordinate-based parsing.
@immutable
final class RawTextBlock {
  /// Creates an immutable [RawTextBlock].
  const RawTextBlock({
    required this.text,
    required this.boundingBox,
    this.angle = 0,
    this.confidence,
  });

  /// Raw recognized text content.
  final String text;

  /// Pixel bounding box of this text fragment in image coordinates.
  final TextBoundingBox boundingBox;

  /// Clockwise rotation angle in degrees (used to compensate tilted photos).
  final double angle;

  /// Optional recognition confidence score in `[0.0, 1.0]`.
  final double? confidence;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is RawTextBlock &&
        other.text == text &&
        other.boundingBox == boundingBox &&
        other.angle == angle &&
        other.confidence == confidence;
  }

  @override
  int get hashCode => Object.hash(text, boundingBox, angle, confidence);

  @override
  String toString() =>
      'RawTextBlock(text: "$text", box: $boundingBox, angle: $angle)';
}
