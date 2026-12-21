import 'package:amitas/core/error/failure.dart';
import 'package:amitas/core/result/result.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill.dart';
import 'package:amitas/features/history/domain/repositories/bill_history_repository.dart';

/// Loads a full [Bill] aggregate from local offline storage by ID.
final class LoadBillUseCase {
  /// Creates a [LoadBillUseCase].
  const LoadBillUseCase(this._repository);

  final BillHistoryRepository _repository;

  /// Returns the hydrated [Bill] or a [StorageFailure] if not found.
  Future<Result<Bill, Failure>> call(String billId) async {
    final result = await _repository.loadBillById(billId);
    return result.flatMap((bill) {
      if (bill == null) {
        return Err(
          StorageFailure(
            message: 'No se encontró la cuenta guardada ($billId).',
            code: 'bill_not_found',
          ),
        );
      }
      return Success(bill);
    });
  }
}
