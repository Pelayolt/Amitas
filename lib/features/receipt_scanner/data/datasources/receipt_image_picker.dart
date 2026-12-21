import 'package:amitas/core/error/failure.dart';
import 'package:amitas/core/result/result.dart';
import 'package:image_picker/image_picker.dart';

/// Source selection for picking a receipt image.
enum ReceiptImageOrigin {
  /// Live device camera capture.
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

/// Concrete [ReceiptImagePicker] backed by `image_picker`.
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
