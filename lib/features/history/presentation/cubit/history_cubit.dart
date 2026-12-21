import 'package:amitas/core/error/failure.dart';
import 'package:amitas/core/result/result.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill.dart';
import 'package:amitas/features/history/domain/usecases/delete_bill_use_case.dart';
import 'package:amitas/features/history/domain/usecases/get_bill_history_use_case.dart';
import 'package:amitas/features/history/domain/usecases/load_bill_use_case.dart';
import 'package:amitas/features/history/domain/usecases/save_bill_use_case.dart';
import 'package:amitas/features/history/presentation/cubit/history_state.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// BLoC Cubit managing the offline Drift/SQLite bill history.
final class HistoryCubit extends Cubit<HistoryState> {
  /// Creates a [HistoryCubit].
  HistoryCubit({
    required GetBillHistoryUseCase getBillHistory,
    required SaveBillUseCase saveBill,
    required LoadBillUseCase loadBill,
    required DeleteBillUseCase deleteBill,
  })  : _getBillHistory = getBillHistory,
        _saveBill = saveBill,
        _loadBill = loadBill,
        _deleteBill = deleteBill,
        super(const HistoryInitial());

  final GetBillHistoryUseCase _getBillHistory;
  final SaveBillUseCase _saveBill;
  final LoadBillUseCase _loadBill;
  final DeleteBillUseCase _deleteBill;

  /// Loads all locally persisted bill entries.
  Future<void> loadHistory() async {
    emit(const HistoryLoading());
    final result = await _getBillHistory();
    switch (result) {
      case Success(:final value):
        emit(HistoryLoaded(value));
      case Err(:final failure):
        emit(HistoryError(failure));
    }
  }

  /// Saves [bill] and refreshes the history list.
  Future<Result<void, Failure>> saveBill(Bill bill) async {
    final result = await _saveBill(bill);
    if (result.isSuccess) {
      await loadHistory();
    }
    return result;
  }

  /// Loads a complete [Bill] aggregate from local SQLite by [billId].
  Future<Result<Bill, Failure>> loadBillById(String billId) {
    return _loadBill(billId);
  }

  /// Deletes the saved bill identified by [billId] and refreshes the list.
  Future<void> deleteBill(String billId) async {
    final result = await _deleteBill(billId);
    switch (result) {
      case Success():
        await loadHistory();
      case Err(:final failure):
        emit(HistoryError(failure));
    }
  }
}
