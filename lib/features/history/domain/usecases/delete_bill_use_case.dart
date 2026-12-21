import 'package:amitas/core/error/failure.dart';
import 'package:amitas/core/result/result.dart';
import 'package:amitas/features/history/domain/repositories/bill_history_repository.dart';

/// Deletes a saved bill from local offline history.
final class DeleteBillUseCase {
  /// Creates a [DeleteBillUseCase].
  const DeleteBillUseCase(this._repository);

  final BillHistoryRepository _repository;

  /// Removes the bill identified by [billId].
  Future<Result<void, Failure>> call(String billId) {
    return _repository.deleteBill(billId);
  }
}
