import 'dart:io';

import 'package:amitas/core/error/failure.dart';
import 'package:amitas/core/result/result.dart';
import 'package:flutter/services.dart';
import 'package:google_mlkit_document_scanner/google_mlkit_document_scanner.dart';
import 'package:image_picker/image_picker.dart';

/// Source selection for picking a receipt image.
enum ReceiptImageOrigin {
  /// Live device camera capture (uses ML Kit Document Scanner on Android with
  /// perspective deskew and edge crop, falling back to `image_picker`).
  camera,

  /// Existing photo selected from the device gallery.
  gallery,
}

/// Adapter interface isolating image picking from Flutter widgets.
abstract interface class ReceiptImagePicker {
  /// Picks an image file path from [origin], returning `Success(null)` when
  /// the user cancels without selecting a photo.
  Future<Result<String?, Failure>> pickImagePath(ReceiptImageOrigin origin);

  /// Whether this picker uses a real hardware source (`true`) or a fake
  /// emulator path (`false`).
  bool get usesDeviceCamera;
}

/// Concrete [ReceiptImagePicker] combining:
/// - **On-device Vision ML Document Scanner** (`google_mlkit_document_scanner`)
///   on Android camera capture: detects receipt edges live, crops out table
///   clutter, de-warps perspective trapezoids, and applies AI lighting cleanup.
/// - **Graceful `image_picker` fallback** on iOS, Gallery imports, or Android
///   devices without Play Services Document Scanner.
final class DeviceReceiptImagePicker implements ReceiptImagePicker {
  /// Creates a [DeviceReceiptImagePicker].
  DeviceReceiptImagePicker({ImagePicker? picker})
      : _picker = picker ?? ImagePicker();

  final ImagePicker _picker;

  @override
  bool get usesDeviceCamera => true;

  @override
  Future<Result<String?, Failure>> pickImagePath(
    ReceiptImageOrigin origin,
  ) async {
    if (origin == ReceiptImageOrigin.camera && Platform.isAndroid) {
      final mlScanResult = await _tryAndroidDocumentScanner();
      if (mlScanResult != null) {
        return mlScanResult;
      }
      // Null indicates Document Scanner unavailable on this device -> fall back
      // transparently to standard camera capture below.
    }

    try {
      final source = switch (origin) {
        ReceiptImageOrigin.camera => ImageSource.camera,
        ReceiptImageOrigin.gallery => ImageSource.gallery,
      };
      final file = await _picker.pickImage(
        source: source,
        imageQuality: 100,
      );
      return Success(file?.path);
    } on Exception catch (error) {
      return Err(
        OcrFailure(
          message: 'No se pudo acceder a la cámara o galería del dispositivo.',
          code: 'image_picker_failed',
          cause: error,
        ),
      );
    }
  }

  /// Launches Google ML Kit's on-device Document Scanner on Android.
  ///
  /// Returns:
  /// - `Success(path)` when a cropped/deskewed receipt JPEG was captured.
  /// - `Success(null)` when the user explicitly cancelled scanning.
  /// - `null` when Play Services Document Scanner is unavailable so the caller
  ///   falls back smoothly to `ImagePicker`.
  Future<Result<String?, Failure>?> _tryAndroidDocumentScanner() async {
    final scanner = DocumentScanner(
      options: DocumentScannerOptions(
        mode: ScannerMode.base,
        isGalleryImport: true,
      ),
    );
    try {
      final result = await scanner.scanDocument();
      final images = result.images;
      if (images == null || images.isEmpty) {
        return const Success(null);
      }
      final rawPath = images.first;
      final normalizedPath = rawPath.startsWith('file://')
          ? Uri.parse(rawPath).toFilePath()
          : rawPath;
      return Success(normalizedPath);
    } on PlatformException catch (error) {
      final msg = '${error.code} ${error.message ?? ''}'.toLowerCase();
      if (msg.contains('cancel')) {
        return const Success(null);
      }
      // Unavailable Play Services / unsupported device -> fallback to camera.
      return null;
    } on MissingPluginException {
      return null;
    } on Exception {
      return null;
    } finally {
      try {
        await scanner.close();
      } on Object {
        // Ignore close errors.
      }
    }
  }
}

/// Fake [ReceiptImagePicker] returning a synthetic path for emulator testing
/// paired with `FakeOcrRepository`.
final class FakeReceiptImagePicker implements ReceiptImagePicker {
  /// Creates a [FakeReceiptImagePicker].
  const FakeReceiptImagePicker({this.fakePath = 'fake://emulator_ticket.jpg'});

  /// Synthetic path returned on every pick call.
  final String fakePath;

  @override
  bool get usesDeviceCamera => false;

  @override
  Future<Result<String?, Failure>> pickImagePath(
    ReceiptImageOrigin origin,
  ) async {
    return Success(fakePath);
  }
}
