import 'package:amitas/core/error/failure.dart';
import 'package:amitas/core/result/result.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill.dart';
import 'package:amitas/features/bill_splitter/domain/usecases/calculate_bill_split_use_case.dart';
import 'package:amitas/features/history/domain/repositories/bill_history_repository.dart';

/// Validates and persists a [Bill] into the local offline history database.
final class SaveBillUseCase {
  /// Creates a [SaveBillUseCase].
  const SaveBillUseCase({
    required BillHistoryRepository repository,
    CalculateBillSplitUseCase calculateBillSplit =
        const CalculateBillSplitUseCase(),
  })  : _repository = repository,
        _calculateBillSplit = calculateBillSplit;

  final BillHistoryRepository _repository;
  final CalculateBillSplitUseCase _calculateBillSplit;

  /// Computes the verified grand total and saves [bill] locally.
  Future<Result<void, Failure>> call(Bill bill) async {
    final splitResult = _calculateBillSplit(bill);
    return switch (splitResult) {
      Success(:final value) => _repository.saveBill(
          bill,
          grandTotal: value.grandTotal,
        ),
      Err(:final failure) => Err(failure),
    };
  }
}
