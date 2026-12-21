import 'package:amitas/features/receipt_scanner/data/preprocessing/receipt_image_preprocessor.dart';
import 'package:image/image.dart' as img;
import 'package:test/test.dart';

void main() {
  test(
      'ReceiptImagePreprocessor normalizes heavy shadow and boosts ink '
      'contrast on synthetic thermal receipt', () {
    // Construct a 160x160 synthetic thermal receipt where the left half is
    // bright yellow-tinted paper (RGB 235, 225, 195) and the right half sits
    // in deep restaurant shadow (RGB 105, 98, 84), with faint dark ink bars on
    // both sides.
    final source = img.Image(width: 160, height: 160);
    for (var y = 0; y < 160; y++) {
      for (var x = 0; x < 160; x++) {
        final inShadow = x >= 80;
        final isInk = y >= 76 &&
            y <= 82 &&
            ((x >= 20 && x <= 50) || (x >= 105 && x <= 135));
        if (inShadow) {
          if (isInk) {
            source.setPixelRgb(x, y, 42, 40, 36);
          } else {
            source.setPixelRgb(x, y, 105, 98, 84);
          }
        } else {
          if (isInk) {
            source.setPixelRgb(x, y, 90, 85, 76);
          } else {
            source.setPixelRgb(x, y, 235, 225, 195);
          }
        }
      }
    }

    final enhanced = ReceiptImagePreprocessor.buildEnhancedReceiptImage(source);

    // Paper background on BOTH bright side and shadowed side (lifted from
    // ~98 up past 215!) should be clean bright paper after illumination
    // division.
    final brightPaper = enhanced.getPixel(30, 30).r;
    final shadowedPaper = enhanced.getPixel(135, 30).r;
    expect(brightPaper, greaterThan(225));
    expect(shadowedPaper, greaterThan(215));

    // Faint ink strokes on BOTH sides should now be dark (< 110) with high
    // readability contrast (> 120 separation from local paper)!
    final brightInk = enhanced.getPixel(35, 79).r;
    final shadowedInk = enhanced.getPixel(120, 79).r;
    expect(brightInk, lessThan(110));
    expect(shadowedInk, lessThan(110));
    expect(brightPaper - brightInk, greaterThan(120));
    expect(shadowedPaper - shadowedInk, greaterThan(120));
  });
}
