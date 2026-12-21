import 'package:amitas/core/error/failure.dart';
import 'package:amitas/core/money/money.dart';
import 'package:amitas/core/result/result.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill.dart';
import 'package:amitas/features/history/domain/entities/saved_bill_entry.dart';

/// Repository contract (Repository + Adapter Pattern) for local offline bill
/// persistence.
abstract interface class BillHistoryRepository {
  /// Persists or updates [bill] alongside its resolved [grandTotal].
  Future<Result<void, Failure>> saveBill(
    Bill bill, {
    required Money grandTotal,
  });

  /// Loads all saved bill summaries ordered from newest to oldest.
  Future<Result<List<SavedBillEntry>, Failure>> getHistory();

  /// Hydrates a complete [Bill] aggregate by [billId], or `null` if absent.
  Future<Result<Bill?, Failure>> loadBillById(String billId);

  /// Permanently removes a saved bill by [billId].
  Future<Result<void, Failure>> deleteBill(String billId);
}
