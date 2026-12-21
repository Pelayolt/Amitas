import 'package:amitas/core/error/failure.dart';
import 'package:amitas/core/result/result.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill_split_summary.dart';

/// Formats a [Bill] and its penny-exact [BillSplitSummary] into a clean,
/// WhatsApp-ready text breakdown (100 % pure Dart).
final class BuildWhatsAppSummaryTextUseCase {
  /// Creates a [BuildWhatsAppSummaryTextUseCase].
  const BuildWhatsAppSummaryTextUseCase();

  /// Generates the formatted WhatsApp summary string.
  Result<String, Failure> call({
    required Bill bill,
    required BillSplitSummary summary,
  }) {
    final buffer = StringBuffer()
      ..writeln('🧾 *${bill.title.trim().isEmpty ? 'Cuenta' : bill.title}*')
      ..writeln('📅 ${_formatDate(bill.createdAt)}')
      ..writeln();

    if (summary.participantShares.isNotEmpty) {
      buffer.writeln('*Reparto por comensal:*');
      for (final share in summary.participantShares) {
        buffer.writeln(
          '• *${share.participant.name}*: *${share.total.format()}*',
        );
        for (final alloc in share.allocations) {
          final fraction = alloc.totalItemShares > 1
              ? ' (${alloc.shares}/${alloc.totalItemShares})'
              : '';
          buffer.writeln(
            '  - ${alloc.itemName}$fraction: ${alloc.amount.format()}',
          );
        }
        if (!share.discountShare.isZero) {
          buffer.writeln('  - Descuento: ${share.discountShare.format()}');
        }
        if (!share.tipShare.isZero) {
          buffer.writeln('  - Propina: +${share.tipShare.format()}');
        }
      }
      buffer.writeln();
    }

    buffer
      ..writeln('────────────────────')
      ..writeln('Subtotal: ${summary.itemsSubtotal.format()}');
    if (!summary.discountTotal.isZero) {
      buffer.writeln('Descuento: ${summary.discountTotal.format()}');
    }
    if (!summary.tipTotal.isZero) {
      buffer.writeln('Propina: +${summary.tipTotal.format()}');
    }
    buffer.writeln('*TOTAL CUENTA: ${summary.grandTotal.format()}*');

    if (!summary.isFullyAssigned) {
      buffer.writeln(
        '⚠️ Faltan ${summary.unassignedTotal.format()} por asignar '
        '(${summary.unassignedItemsCount} art.)',
      );
    }

    buffer
      ..writeln()
      ..write('Dividido al céntimo con *A Mitas*');

    return Success(buffer.toString());
  }

  static String _formatDate(DateTime date) {
    final local = date.toLocal();
    final day = local.day.toString().padLeft(2, '0');
    final month = local.month.toString().padLeft(2, '0');
    final year = local.year.toString();
    return '$day/$month/$year';
  }
}
