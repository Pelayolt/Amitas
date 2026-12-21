import 'dart:typed_data';

import 'package:amitas/core/result/result.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill_split_summary.dart';
import 'package:amitas/features/history/domain/usecases/save_bill_use_case.dart';
import 'package:amitas/features/summary_export/domain/usecases/export_summary_use_case.dart';
import 'package:amitas/features/summary_export/presentation/cubit/summary_export_state.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// BLoC Cubit coordinating 1-tap PNG/WhatsApp export and local Drift saving.
final class SummaryExportCubit extends Cubit<SummaryExportState> {
  /// Creates a [SummaryExportCubit].
  SummaryExportCubit({
    required ExportSummaryUseCase exportSummary,
    required SaveBillUseCase saveBill,
  })  : _exportSummary = exportSummary,
        _saveBill = saveBill,
        super(const SummaryExportIdle());

  final ExportSummaryUseCase _exportSummary;
  final SaveBillUseCase _saveBill;

  /// Shares the formatted WhatsApp text summary.
  Future<void> shareAsText({
    required Bill bill,
    required BillSplitSummary summary,
  }) async {
    emit(const SummaryExportBusy('Preparando resumen para compartir...'));
    final result = await _exportSummary.shareAsText(
      bill: bill,
      summary: summary,
    );
    switch (result) {
      case Success():
        emit(const SummaryExportSuccess('Resumen listo para compartir.'));
      case Err(:final failure):
        emit(SummaryExportError(failure));
    }
  }

  /// Shares the rendered `RepaintBoundary` PNG card bytes.
  Future<void> shareAsPng({
    required Uint8List pngBytes,
    required Bill bill,
    required BillSplitSummary summary,
  }) async {
    emit(const SummaryExportBusy('Preparando tarjeta PNG...'));
    final result = await _exportSummary.shareAsPng(
      pngBytes: pngBytes,
      bill: bill,
      summary: summary,
    );
    switch (result) {
      case Success():
        emit(const SummaryExportSuccess('Tarjeta PNG lista para compartir.'));
      case Err(:final failure):
        emit(SummaryExportError(failure));
    }
  }

  /// Persists [bill] into the local offline Drift/SQLite history.
  Future<void> saveToHistory(Bill bill) async {
    emit(const SummaryExportBusy('Guardando cuenta en el historial local...'));
    final result = await _saveBill(bill);
    switch (result) {
      case Success():
        emit(
          const SummaryExportSuccess(
            'Cuenta guardada en tu historial offline.',
          ),
        );
      case Err(:final failure):
        emit(SummaryExportError(failure));
    }
  }

  /// Resets the state back to idle.
  void reset() => emit(const SummaryExportIdle());
}
