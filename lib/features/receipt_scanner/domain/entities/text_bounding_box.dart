import 'dart:math' as math;

import 'package:meta/meta.dart';

/// Pure Dart 2D bounding box representing pixel coordinates of an OCR fragment.
///
/// Decouples the domain layer from Flutter's `dart:ui` `Rect` so all OCR
/// parsing logic runs under `dart test` without an emulator.
@immutable
final class TextBoundingBox {
  /// Creates a [TextBoundingBox] from edge coordinates.
  const TextBoundingBox({
    required this.left,
    required this.top,
    required this.right,
    required this.bottom,
  });

  /// Creates a [TextBoundingBox] from origin ([left], [top]) and size.
  const TextBoundingBox.fromLTWH(
    this.left,
    this.top,
    double width,
    double height,
  )   : right = left + width,
        bottom = top + height;

  /// Left edge X coordinate.
  final double left;

  /// Top edge Y coordinate.
  final double top;

  /// Right edge X coordinate.
  final double right;

  /// Bottom edge Y coordinate.
  final double bottom;

  /// Horizontal span of this box.
  double get width => math.max(0, right - left);

  /// Vertical span of this box.
  double get height => math.max(0, bottom - top);

  /// Horizontal center X coordinate.
  double get centerX => (left + right) / 2;

  /// Vertical center Y coordinate.
  double get centerY => (top + bottom) / 2;

  /// Whether this box overlaps [other] along the X axis by at least
  /// [minOverlapRatio] of the narrower box width.
  bool overlapsHorizontally(
    TextBoundingBox other, {
    double minOverlapRatio = 0.35,
  }) {
    final overlap = math.min(right, other.right) - math.max(left, other.left);
    if (overlap <= 0) return false;
    final minWidth = math.min(width, other.width);
    if (minWidth <= 0) return false;
    return (overlap / minWidth) >= minOverlapRatio;
  }

  /// Whether this box overlaps [other] along the Y axis by at least
  /// [minOverlapRatio] of the shorter box height.
  bool overlapsVertically(
    TextBoundingBox other, {
    double minOverlapRatio = 0.4,
  }) {
    final overlap = math.min(bottom, other.bottom) - math.max(top, other.top);
    if (overlap <= 0) return false;
    final minHeight = math.min(height, other.height);
    if (minHeight <= 0) return false;
    return (overlap / minHeight) >= minOverlapRatio;
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is TextBoundingBox &&
        other.left == left &&
        other.top == top &&
        other.right == right &&
        other.bottom == bottom;
  }

  @override
  int get hashCode => Object.hash(left, top, right, bottom);

  @override
  String toString() =>
      'TextBoundingBox(l: $left, t: $top, r: $right, b: $bottom)';
}
