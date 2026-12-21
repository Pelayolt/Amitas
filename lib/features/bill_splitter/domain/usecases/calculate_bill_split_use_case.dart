import 'package:amitas/core/error/failure.dart';
import 'package:amitas/core/result/result.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill_split_summary.dart';
import 'package:amitas/features/bill_splitter/domain/strategies/by_item_split_strategy.dart';
import 'package:amitas/features/bill_splitter/domain/strategies/split_strategy.dart';

/// Computes the penny-exact [BillSplitSummary] for a [Bill] using the
/// configured [SplitStrategy].
///
/// Never throws exceptions across the domain boundary; all validation or
/// invariant errors are returned as `Err(Failure)`.
final class CalculateBillSplitUseCase {
  /// Creates a [CalculateBillSplitUseCase] with an optional default strategy.
  const CalculateBillSplitUseCase({
    SplitStrategy defaultStrategy = const ByItemSplitStrategy(),
  }) : _defaultStrategy = defaultStrategy;

  final SplitStrategy _defaultStrategy;

  /// Executes the split calculation for [bill].
  ///
  /// Pass [strategy] to override the default strategy (e.g. switch between
  /// [ByItemSplitStrategy] and `EqualSplitStrategy`).
  Result<BillSplitSummary, Failure> call(
    Bill bill, {
    SplitStrategy? strategy,
  }) {
    return (strategy ?? _defaultStrategy).calculate(bill);
  }
}
