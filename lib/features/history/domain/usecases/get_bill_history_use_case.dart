import 'package:amitas/core/error/failure.dart';
import 'package:amitas/core/result/result.dart';
import 'package:amitas/features/history/domain/entities/saved_bill_entry.dart';
import 'package:amitas/features/history/domain/repositories/bill_history_repository.dart';

/// Fetches all locally stored bill entries ordered newest-first.
final class GetBillHistoryUseCase {
  /// Creates a [GetBillHistoryUseCase].
  const GetBillHistoryUseCase(this._repository);

  final BillHistoryRepository _repository;

  /// Executes the history lookup.
  Future<Result<List<SavedBillEntry>, Failure>> call() {
    return _repository.getHistory();
  }
}
