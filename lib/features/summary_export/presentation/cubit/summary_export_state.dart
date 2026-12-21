import 'package:amitas/core/error/failure.dart';
import 'package:meta/meta.dart';

/// Immutable UDF states for the 1-tap summary export & save actions.
@immutable
sealed class SummaryExportState {
  /// Creates a [SummaryExportState].
  const SummaryExportState();
}

/// Ready to export PNG, share text, or save locally.
final class SummaryExportIdle extends SummaryExportState {
  /// Creates a [SummaryExportIdle].
  const SummaryExportIdle();
}

/// Export or save action currently executing.
final class SummaryExportBusy extends SummaryExportState {
  /// Creates a [SummaryExportBusy].
  const SummaryExportBusy(this.label);

  /// Short action label (e.g. `'Generando tarjeta PNG...'`).
  final String label;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is SummaryExportBusy && other.label == label;
  }

  @override
  int get hashCode => label.hashCode;
}

/// Last export or local save succeeded.
final class SummaryExportSuccess extends SummaryExportState {
  /// Creates a [SummaryExportSuccess].
  const SummaryExportSuccess(this.message);

  /// Confirmation text shown to the user.
  final String message;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is SummaryExportSuccess && other.message == message;
  }

  @override
  int get hashCode => message.hashCode;
}

/// Last export or local save failed with a typed [Failure].
final class SummaryExportError extends SummaryExportState {
  /// Creates a [SummaryExportError].
  const SummaryExportError(this.failure);

  /// Typed failure.
  final Failure failure;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is SummaryExportError && other.failure == failure;
  }

  @override
  int get hashCode => failure.hashCode;
}
