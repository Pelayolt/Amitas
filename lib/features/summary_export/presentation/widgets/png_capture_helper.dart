import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:amitas/core/error/failure.dart';
import 'package:amitas/core/result/result.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Captures a `RepaintBoundary` widget into high-DPI PNG bytes, returning a
/// typed [Result] so Flutter pages remain free of raw `try/catch` blocks.
abstract final class PngCaptureHelper {
  /// Renders the [RenderRepaintBoundary] referenced by [boundaryKey] into PNG
  /// bytes at [pixelRatio].
  static Future<Result<Uint8List, Failure>> captureBoundaryToPng(
    GlobalKey boundaryKey, {
    double pixelRatio = 3.0,
  }) async {
    try {
      final renderObject = boundaryKey.currentContext?.findRenderObject();
      if (renderObject is! RenderRepaintBoundary) {
        return const Err(
          ExportFailure(
            message: 'La tarjeta de resumen aún no está lista para exportar.',
            code: 'boundary_not_ready',
          ),
        );
      }

      final image = await renderObject.toImage(pixelRatio: pixelRatio);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();

      if (byteData == null) {
        return const Err(
          ExportFailure(
            message: 'No se pudieron codificar los píxeles de la tarjeta PNG.',
            code: 'png_encode_failed',
          ),
        );
      }

      return Success(byteData.buffer.asUint8List());
    } on Exception catch (error) {
      return Err(
        ExportFailure(
          message: 'Error al capturar la tarjeta de resumen como imagen.',
          code: 'png_capture_failed',
          cause: error,
        ),
      );
    }
  }
}
