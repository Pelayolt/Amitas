import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;

/// Paths to temporary preprocessed receipt images produced offline before
/// running dual-pass ML Kit OCR.
final class PreprocessedReceiptImages {
  /// Creates a [PreprocessedReceiptImages] container.
  const PreprocessedReceiptImages({
    required this.uprightOriginalPath,
    required this.enhancedPath,
  });

  /// EXIF-baked upright image resized to optimal ML Kit resolution.
  final String uprightOriginalPath;

  /// Illumination-normalized, contrast-stretched, sharpened thermal-receipt
  /// image optimized for dim bars, shadows, and faded thermal ink.
  final String enhancedPath;

  /// Deletes temporary preprocessed files safely.
  Future<void> cleanup() async {
    for (final path in [uprightOriginalPath, enhancedPath]) {
      try {
        final file = File(path);
        if (file.existsSync()) {
          await file.delete();
        }
      } on Object {
        // Ignore temp file cleanup errors.
      }
    }
  }
}

/// Offline image preprocessor tailored for thermal Spanish receipts.
///
/// Runs inside a background [Isolate] so the Flutter UI stays 60 fps while:
/// 1. Baking EXIF orientation upright (crucial on Samsung/Android cameras).
/// 2. Scaling into ML Kit's sweet spot (`1200..2200px` longest edge).
/// 3. Removing shadows, warm amber bar lighting, and paper yellowing via fast
///    local background illumination division (`src / localBg`).
/// 4. Applying soft percentile contrast stretching + light 3×3 unsharp masking
///    so faded thermal digits and decimal commas `,`/`.` stay crisp without
///    breaking thin strokes like binary thresholding does.
final class ReceiptImagePreprocessor {
  /// Creates a [ReceiptImagePreprocessor].
  const ReceiptImagePreprocessor();

  static const int _maxLongestSide = 2200;
  static const int _minLongestSide = 1100;

  /// Preprocesses [sourceImagePath] into temporary upright & enhanced JPEGs.
  ///
  /// Returns `null` if decoding fails so callers can gracefully fall back to
  /// passing [sourceImagePath] directly to ML Kit.
  Future<PreprocessedReceiptImages?> preprocess(String sourceImagePath) async {
    final sourceFile = File(sourceImagePath);
    if (!sourceFile.existsSync()) return null;

    final tempDirPath = Directory.systemTemp.path;
    final stamp = DateTime.now().microsecondsSinceEpoch;
    final uprightPath = p.join(tempDirPath, 'amitas_ocr_upright_$stamp.jpg');
    final enhancedPath = p.join(tempDirPath, 'amitas_ocr_enhanced_$stamp.jpg');

    try {
      final ok = await Isolate.run(
        () => _processInIsolate(
          sourceImagePath: sourceImagePath,
          uprightPath: uprightPath,
          enhancedPath: enhancedPath,
        ),
      );
      if (!ok) return null;
      return PreprocessedReceiptImages(
        uprightOriginalPath: uprightPath,
        enhancedPath: enhancedPath,
      );
    } on Object {
      return null;
    }
  }

  /// Pure image enhancement routine exposed for unit testing without temp IO.
  static img.Image buildEnhancedReceiptImage(img.Image upright) {
    final w = upright.width;
    final h = upright.height;
    final pixelCount = w * h;

    // 1. Extract weighted luminance grayscale buffer.
    final gray = Uint8List(pixelCount);
    var idx = 0;
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final px = upright.getPixel(x, y);
        final lum = (px.r * 0.299 + px.g * 0.587 + px.b * 0.114).round();
        gray[idx++] = lum.clamp(0, 255);
      }
    }

    // 2. Estimate smooth local illumination field at 1/8 resolution using a
    //    fast separable 2-pass box blur, then divide out shadows/tint.
    final bgW = math.max(8, w ~/ 8);
    final bgH = math.max(8, h ~/ 8);
    final small = Uint8List(bgW * bgH);
    for (var sy = 0; sy < bgH; sy++) {
      final srcY = ((sy + 0.5) * h / bgH).floor().clamp(0, h - 1);
      final rowOffset = srcY * w;
      for (var sx = 0; sx < bgW; sx++) {
        final srcX = ((sx + 0.5) * w / bgW).floor().clamp(0, w - 1);
        small[sy * bgW + sx] = gray[rowOffset + srcX];
      }
    }

    final radius = math.max(3, math.min(bgW, bgH) ~/ 18);
    final bg = _separableBoxBlur(
      _separableBoxBlur(small, bgW, bgH, radius),
      bgW,
      bgH,
      radius,
    );

    final normalized = Uint8List(pixelCount);
    final histogram = Int32List(256);

    for (var y = 0; y < h; y++) {
      final fy = (y * (bgH - 1)) / math.max(1, h - 1);
      final y0 = fy.floor();
      final y1 = math.min(bgH - 1, y0 + 1);
      final ty = fy - y0;
      final rowOff = y * w;
      final bgRow0 = y0 * bgW;
      final bgRow1 = y1 * bgW;

      for (var x = 0; x < w; x++) {
        final fx = (x * (bgW - 1)) / math.max(1, w - 1);
        final x0 = fx.floor();
        final x1 = math.min(bgW - 1, x0 + 1);
        final tx = fx - x0;

        final top = bg[bgRow0 + x0] * (1 - tx) + bg[bgRow0 + x1] * tx;
        final bot = bg[bgRow1 + x0] * (1 - tx) + bg[bgRow1 + x1] * tx;
        final localBg = math.max<double>(28, top * (1 - ty) + bot * ty);

        final val =
            ((gray[rowOff + x] * 246.0) / localBg).round().clamp(0, 255);
        normalized[rowOff + x] = val;
        histogram[val] += 1;
      }
    }

    // 3. Soft percentile contrast stretch: push paper background to clean
    //    white (255) and stretch thermal ink downward while preserving
    //    anti-aliased strokes for ML Kit's CNN.
    final lowTarget = (pixelCount * 0.012).round();
    final highTarget = (pixelCount * 0.68).round();
    var pLow = 0;
    var pHigh = 255;
    var cumulative = 0;
    for (var v = 0; v < 256; v++) {
      cumulative += histogram[v];
      if (cumulative >= lowTarget) {
        pLow = v;
        break;
      }
    }
    cumulative = 0;
    for (var v = 0; v < 256; v++) {
      cumulative += histogram[v];
      if (cumulative >= highTarget) {
        pHigh = v;
        break;
      }
    }

    final span = math.max(24, pHigh - pLow);
    final stretched = Uint8List(pixelCount);
    for (var i = 0; i < pixelCount; i++) {
      final remapped = (((normalized[i] - pLow) * 248.0) / span + 7.0)
          .round()
          .clamp(0, 255);
      stretched[i] = remapped;
    }

    // 4. Gentle 3×3 unsharp mask to sharpen faint thermal digits & commas.
    final out = img.Image(width: w, height: h);
    for (var y = 0; y < h; y++) {
      final ym = math.max(0, y - 1) * w;
      final yc = y * w;
      final yp = math.min(h - 1, y + 1) * w;
      for (var x = 0; x < w; x++) {
        final xm = math.max(0, x - 1);
        final xp = math.min(w - 1, x + 1);
        final center = stretched[yc + x];
        final blur3 = (stretched[ym + xm] +
                stretched[ym + x] +
                stretched[ym + xp] +
                stretched[yc + xm] +
                center +
                stretched[yc + xp] +
                stretched[yp + xm] +
                stretched[yp + x] +
                stretched[yp + xp]) /
            9.0;
        final sharpened =
            (center + 0.55 * (center - blur3)).round().clamp(0, 255);
        out.setPixelRgb(x, y, sharpened, sharpened, sharpened);
      }
    }

    return out;
  }

  static bool _processInIsolate({
    required String sourceImagePath,
    required String uprightPath,
    required String enhancedPath,
  }) {
    final bytes = File(sourceImagePath).readAsBytesSync();
    final decoded = img.decodeImage(bytes);
    if (decoded == null || decoded.width < 16 || decoded.height < 16) {
      return false;
    }

    var upright = img.bakeOrientation(decoded);
    final longest = math.max(upright.width, upright.height);
    if (longest > _maxLongestSide) {
      final scale = _maxLongestSide / longest;
      upright = img.copyResize(
        upright,
        width: (upright.width * scale).round(),
        height: (upright.height * scale).round(),
        interpolation: img.Interpolation.cubic,
      );
    } else if (longest < _minLongestSide) {
      final scale = math.min<double>(2, _minLongestSide / longest);
      upright = img.copyResize(
        upright,
        width: (upright.width * scale).round(),
        height: (upright.height * scale).round(),
        interpolation: img.Interpolation.cubic,
      );
    }

    final enhanced = buildEnhancedReceiptImage(upright);

    File(uprightPath).writeAsBytesSync(img.encodeJpg(upright, quality: 95));
    File(enhancedPath).writeAsBytesSync(img.encodeJpg(enhanced, quality: 95));
    return true;
  }

  static Uint8List _separableBoxBlur(
    Uint8List src,
    int w,
    int h,
    int radius,
  ) {
    final temp = Uint8List(w * h);
    final out = Uint8List(w * h);

    // Horizontal pass with running sum.
    for (var y = 0; y < h; y++) {
      final row = y * w;
      for (var x = 0; x < w; x++) {
        final xStart = math.max(0, x - radius);
        final xEnd = math.min(w - 1, x + radius);
        var sum = 0;
        for (var k = xStart; k <= xEnd; k++) {
          sum += src[row + k];
        }
        temp[row + x] = (sum / (xEnd - xStart + 1)).round();
      }
    }

    // Vertical pass.
    for (var x = 0; x < w; x++) {
      for (var y = 0; y < h; y++) {
        final yStart = math.max(0, y - radius);
        final yEnd = math.min(h - 1, y + radius);
        var sum = 0;
        for (var k = yStart; k <= yEnd; k++) {
          sum += temp[k * w + x];
        }
        out[y * w + x] = (sum / (yEnd - yStart + 1)).round();
      }
    }

    return out;
  }
}
