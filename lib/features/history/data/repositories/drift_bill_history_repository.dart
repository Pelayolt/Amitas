import 'package:amitas/core/error/failure.dart';
import 'package:amitas/core/money/money.dart';
import 'package:amitas/core/result/result.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill.dart';
import 'package:amitas/features/history/data/datasources/amitas_database.dart';
import 'package:amitas/features/history/data/models/bill_json_codec.dart';
import 'package:amitas/features/history/domain/entities/saved_bill_entry.dart';
import 'package:amitas/features/history/domain/repositories/bill_history_repository.dart';
import 'package:drift/drift.dart';

/// Concrete [BillHistoryRepository] implementation backed by local Drift/SQLite.
final class DriftBillHistoryRepository implements BillHistoryRepository {
  /// Creates a [DriftBillHistoryRepository].
  const DriftBillHistoryRepository({
    required AmitasDatabase database,
    BillJsonCodec codec = const BillJsonCodec(),
  })  : _database = database,
        _codec = codec;

  final AmitasDatabase _database;
  final BillJsonCodec _codec;

  @override
  Future<Result<void, Failure>> saveBill(
    Bill bill, {
    required Money grandTotal,
  }) async {
    try {
      final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
      final companion = StoredBillsCompanion.insert(
        id: bill.id,
        title: bill.title,
        currencyCode: bill.currencyCode,
        createdAtEpochMs: bill.createdAt.toUtc().millisecondsSinceEpoch,
        updatedAtEpochMs: nowMs,
        grandTotalCents: grandTotal.cents,
        participantCount: bill.participants.length,
        itemCount: bill.items.length,
        isLocked: Value(bill.isLocked),
        payloadJson: _codec.encode(bill),
      );
      await _database.upsertStoredBill(companion);
      return const Success(null);
    } on Exception catch (error) {
      return Err(
        StorageFailure(
          message: 'No se pudo guardar la cuenta en el historial local.',
          code: 'storage_save_failed',
          cause: error,
        ),
      );
    }
  }

  @override
  Future<Result<List<SavedBillEntry>, Failure>> getHistory() async {
    try {
      final rows = await _database.fetchAllOrdered();
      final entries = [
        for (final row in rows)
          SavedBillEntry(
            id: row.id,
            title: row.title,
            createdAt: DateTime.fromMillisecondsSinceEpoch(
              row.createdAtEpochMs,
              isUtc: true,
            ),
            grandTotal: Money.fromCents(
              row.grandTotalCents,
              currencyCode: row.currencyCode,
            ),
            participantCount: row.participantCount,
            itemCount: row.itemCount,
            isLocked: row.isLocked,
          ),
      ];
      return Success(entries);
    } on Exception catch (error) {
      return Err(
        StorageFailure(
          message: 'No se pudo cargar el historial local de cuentas.',
          code: 'storage_read_failed',
          cause: error,
        ),
      );
    }
  }

  @override
  Future<Result<Bill?, Failure>> loadBillById(String billId) async {
    try {
      final row = await _database.findById(billId);
      if (row == null) return const Success(null);
      return Success(_codec.decode(row.payloadJson));
    } on Object catch (error) {
      return Err(
        StorageFailure(
          message: 'No se pudo abrir la cuenta guardada.',
          code: 'storage_decode_failed',
          cause: error,
        ),
      );
    }
  }

  @override
  Future<Result<void, Failure>> deleteBill(String billId) async {
    try {
      await _database.deleteById(billId);
      return const Success(null);
    } on Exception catch (error) {
      return Err(
        StorageFailure(
          message: 'No se pudo eliminar la cuenta del historial.',
          code: 'storage_delete_failed',
          cause: error,
        ),
      );
    }
  }
}
