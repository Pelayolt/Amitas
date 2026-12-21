import 'dart:typed_data';

import 'package:amitas/core/error/failure.dart';
import 'package:amitas/core/result/result.dart';

/// Repository contract (Repository + Adapter Pattern) for sharing text and
/// rendered PNG summary cards via the platform share sheet (e.g. WhatsApp).
abstract interface class ShareRepository {
  /// Shares plain/WhatsApp-formatted [text] with an optional [subject].
  Future<Result<void, Failure>> shareText({
    required String text,
    String? subject,
  });

  /// Shares an in-memory PNG image [pngBytes] saved under [fileName] with an
  /// optional caption [text] and [subject].
  Future<Result<void, Failure>> sharePngBytes({
    required Uint8List pngBytes,
    required String fileName,
    String? text,
    String? subject,
  });
}
