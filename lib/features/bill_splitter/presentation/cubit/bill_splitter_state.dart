import 'package:amitas/core/error/failure.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill.dart';
import 'package:amitas/features/bill_splitter/domain/entities/bill_split_summary.dart';
import 'package:amitas/features/bill_splitter/domain/strategies/split_strategy.dart';
import 'package:meta/meta.dart';

/// Immutable UDF states for the tactile bill-splitting table screen.
@immutable
sealed class BillSplitterState {
  /// Creates a [BillSplitterState].
  const BillSplitterState();
}

/// No bill is currently loaded into the splitter.
final class BillSplitterEmpty extends BillSplitterState {
  /// Creates a [BillSplitterEmpty].
  const BillSplitterEmpty();
}

/// Active bill-splitting table state containing the single-source-of-truth
/// [bill] and its exact recalculated [summary].
final class BillSplitterActive extends BillSplitterState {
  /// Creates a [BillSplitterActive].
  const BillSplitterActive({
    required this.bill,
    required this.summary,
    required this.strategy,
    this.activeParticipantId,
    this.transientError,
    this.transientNotice,
  });

  /// Current immutable bill aggregate.
  final Bill bill;

  /// Latest penny-exact split summary computed by [strategy].
  final BillSplitSummary summary;

  /// Active splitting strategy (`ByItemSplitStrategy` or `EqualSplitStrategy`).
  final SplitStrategy strategy;

  /// Currently selected diner ID for 1-thumb quick dish tapping.
  final String? activeParticipantId;

  /// Optional one-shot failure message surfaced to the UI via a snackbar.
  final Failure? transientError;

  /// Optional one-shot info message surfaced to the UI via a snackbar.
  final String? transientNotice;

  /// Returns an updated copy of this state.
  BillSplitterActive copyWith({
    Bill? bill,
    BillSplitSummary? summary,
    SplitStrategy? strategy,
    String? activeParticipantId,
    bool clearActiveParticipant = false,
    Failure? transientError,
    bool clearTransientError = false,
    String? transientNotice,
    bool clearTransientNotice = false,
  }) {
    return BillSplitterActive(
      bill: bill ?? this.bill,
      summary: summary ?? this.summary,
      strategy: strategy ?? this.strategy,
      activeParticipantId: clearActiveParticipant
          ? null
          : (activeParticipantId ?? this.activeParticipantId),
      transientError:
          clearTransientError ? null : (transientError ?? this.transientError),
      transientNotice: clearTransientNotice
          ? null
          : (transientNotice ?? this.transientNotice),
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is BillSplitterActive &&
        other.bill == bill &&
        other.summary == summary &&
        other.strategy.id == strategy.id &&
        other.activeParticipantId == activeParticipantId &&
        other.transientError == transientError &&
        other.transientNotice == transientNotice;
  }

  @override
  int get hashCode => Object.hash(
        bill,
        summary,
        strategy.id,
        activeParticipantId,
        transientError,
        transientNotice,
      );
}
