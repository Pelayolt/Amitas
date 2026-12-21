import 'dart:typed_data';

import 'package:amitas/core/error/failure.dart';
import 'package:amitas/core/result/result.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill_split_summary.dart';
import 'package:amitas/features/summary_export/domain/repositories/share_repository.dart';
import 'package:amitas/features/summary_export/domain/usecases/build_whatsapp_summary_text_use_case.dart';

/// Exports a [BillSplitSummary] either as WhatsApp-ready formatted text or as
/// a rendered PNG summary card via [ShareRepository].
final class ExportSummaryUseCase {
  /// Creates an [ExportSummaryUseCase].
  const ExportSummaryUseCase({
    required ShareRepository shareRepository,
    BuildWhatsAppSummaryTextUseCase buildTextUseCase =
        const BuildWhatsAppSummaryTextUseCase(),
  })  : _shareRepository = shareRepository,
        _buildTextUseCase = buildTextUseCase;

  final ShareRepository _shareRepository;
  final BuildWhatsAppSummaryTextUseCase _buildTextUseCase;

  /// Shares the formatted text breakdown via the platform share sheet.
  Future<Result<void, Failure>> shareAsText({
    required Bill bill,
    required BillSplitSummary summary,
  }) async {
    final textResult = _buildTextUseCase(bill: bill, summary: summary);
    return switch (textResult) {
      Success(:final value) => _shareRepository.shareText(
          text: value,
          subject: 'Cuenta ${bill.title} — A Mitas',
        ),
      Err(:final failure) => Err(failure),
    };
  }

  /// Shares a rendered PNG summary card via the platform share sheet.
  Future<Result<void, Failure>> shareAsPng({
    required Uint8List pngBytes,
    required Bill bill,
    required BillSplitSummary summary,
  }) async {
    if (pngBytes.isEmpty) {
      return const Err(
        ExportFailure(
          message: 'No se pudo generar la imagen PNG del resumen.',
          code: 'empty_png_bytes',
        ),
      );
    }

    final slug = _sanitizeFileName(bill.title);
    return _shareRepository.sharePngBytes(
      pngBytes: pngBytes,
      fileName: 'a_mitas_$slug.png',
      text: 'Resumen de *${bill.title}* (${summary.grandTotal.format()}) — '
          'A Mitas',
      subject: 'Cuenta ${bill.title} — A Mitas',
    );
  }

  static String _sanitizeFileName(String raw) {
    final normalized = raw
        .toLowerCase()
        .replaceAll(RegExp('[^a-z0-9]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    return normalized.isEmpty ? 'cuenta' : normalized;
  }
}
