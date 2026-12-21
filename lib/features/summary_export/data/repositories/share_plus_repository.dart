import 'dart:io';
import 'dart:typed_data';

import 'package:amitas/core/error/failure.dart';
import 'package:amitas/core/result/result.dart';
import 'package:amitas/features/summary_export/domain/repositories/share_repository.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

/// Concrete [ShareRepository] adapter backed by `share_plus` and
/// `path_provider` for 1-tap WhatsApp text and PNG card sharing.
final class SharePlusRepository implements ShareRepository {
  /// Creates a [SharePlusRepository].
  const SharePlusRepository();

  @override
  Future<Result<void, Failure>> shareText({
    required String text,
    String? subject,
  }) async {
    try {
      await Share.share(text, subject: subject);
      return const Success(null);
    } on Exception catch (error) {
      return Err(
        ExportFailure(
          message: 'No se pudo abrir el menú de compartir.',
          code: 'share_text_failed',
          cause: error,
        ),
      );
    }
  }

  @override
  Future<Result<void, Failure>> sharePngBytes({
    required Uint8List pngBytes,
    required String fileName,
    String? text,
    String? subject,
  }) async {
    try {
      final tempDir = await getTemporaryDirectory();
      final file = File(p.join(tempDir.path, fileName));
      await file.writeAsBytes(pngBytes, flush: true);

      await Share.shareXFiles(
        [XFile(file.path, mimeType: 'image/png')],
        text: text,
        subject: subject,
      );
      return const Success(null);
    } on Exception catch (error) {
      return Err(
        ExportFailure(
          message: 'No se pudo compartir la tarjeta PNG del resumen.',
          code: 'share_png_failed',
          cause: error,
        ),
      );
    }
  }
}
