import 'package:amitas/core/error/failure.dart';
import 'package:amitas/features/history/domain/entities/saved_bill_entry.dart';
import 'package:meta/meta.dart';

/// Immutable UDF states for the offline bill history list.
@immutable
sealed class HistoryState {
  /// Creates a [HistoryState].
  const HistoryState();
}

/// Initial state before local SQLite history has been queried.
final class HistoryInitial extends HistoryState {
  /// Creates a [HistoryInitial].
  const HistoryInitial();
}

/// Loading state while reading from local Drift/SQLite storage.
final class HistoryLoading extends HistoryState {
  /// Creates a [HistoryLoading].
  const HistoryLoading();
}

/// Loaded state holding saved offline bills ordered newest-first.
final class HistoryLoaded extends HistoryState {
  /// Creates a [HistoryLoaded].
  HistoryLoaded(List<SavedBillEntry> entries)
      : entries = List<SavedBillEntry>.unmodifiable(entries);

  /// All locally stored bill entries.
  final List<SavedBillEntry> entries;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! HistoryLoaded || other.entries.length != entries.length) {
      return false;
    }
    for (var i = 0; i < entries.length; i++) {
      if (other.entries[i] != entries[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hashAll(entries);
}

/// Failure state when local storage cannot be queried.
final class HistoryError extends HistoryState {
  /// Creates a [HistoryError].
  const HistoryError(this.failure);

  /// Typed storage failure.
  final Failure failure;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is HistoryError && other.failure == failure;
  }

  @override
  int get hashCode => failure.hashCode;
}
