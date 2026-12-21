import 'package:amitas/core/error/failure.dart';
import 'package:amitas/core/result/result.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill_split_summary.dart';

/// Strategy contract (Open/Closed Principle) for splitting a [Bill] into
/// penny-exact participant shares.
abstract interface class SplitStrategy {
  /// Stable identifier for this splitting strategy (e.g. `by_item`, `equal`).
  String get id;

  /// Calculates the exact split for [bill], returning a [Result] without
  /// throwing domain exceptions.
  Result<BillSplitSummary, Failure> calculate(Bill bill);
}
