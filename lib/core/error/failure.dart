import 'package:meta/meta.dart';

/// Base sealed class for all typed failures across the application.
///
/// Domain use cases and repositories return `Result<T, Failure>` instead of
/// throwing exceptions across architectural boundaries.
@immutable
sealed class Failure {
  /// Creates a typed [Failure] with a diagnostic [message] and stable [code].
  const Failure({
    required this.message,
    required this.code,
    this.cause,
  });

  /// Human-readable description of what went wrong.
  final String message;

  /// Machine-readable error code suitable for localization and branching.
  final String code;

  /// Optional underlying error object for logging/debugging.
  final Object? cause;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other.runtimeType == runtimeType &&
        other is Failure &&
        other.message == message &&
        other.code == code &&
        other.cause == cause;
  }

  @override
  int get hashCode => Object.hash(runtimeType, message, code, cause);

  @override
  String toString() {
    final name = switch (this) {
      ValidationFailure() => 'ValidationFailure',
      DomainFailure() => 'DomainFailure',
      OcrFailure() => 'OcrFailure',
      StorageFailure() => 'StorageFailure',
      P2pFailure() => 'P2pFailure',
      ExportFailure() => 'ExportFailure',
    };
    return '$name(code: $code, message: $message)';
  }
}

/// Failure caused by invalid input data or broken value invariants.
final class ValidationFailure extends Failure {
  /// Creates a [ValidationFailure].
  const ValidationFailure({
    required super.message,
    super.code = 'validation_error',
    super.cause,
  });
}

/// Failure caused by violating a business rule in the domain layer.
final class DomainFailure extends Failure {
  /// Creates a [DomainFailure].
  const DomainFailure({
    required super.message,
    super.code = 'domain_error',
    super.cause,
  });

  /// Creates a failure indicating that a bill is locked for editing.
  const DomainFailure.billLocked()
      : super(
          message: 'La cuenta está bloqueada y no admite cambios.',
          code: 'bill_locked',
        );
}

/// Failure originating from local OCR extraction or receipt parsing.
final class OcrFailure extends Failure {
  /// Creates an [OcrFailure].
  const OcrFailure({
    required super.message,
    super.code = 'ocr_error',
    super.cause,
  });
}

/// Failure originating from offline local storage (Drift / SQLite).
final class StorageFailure extends Failure {
  /// Creates a [StorageFailure].
  const StorageFailure({
    required super.message,
    super.code = 'storage_error',
    super.cause,
  });
}

/// Failure originating from P2P WebRTC transport, signaling, or compression.
final class P2pFailure extends Failure {
  /// Creates a [P2pFailure].
  const P2pFailure({
    required super.message,
    super.code = 'p2p_error',
    super.cause,
  });
}

/// Failure originating from image rendering or sharing summaries.
final class ExportFailure extends Failure {
  /// Creates an [ExportFailure].
  const ExportFailure({
    required super.message,
    super.code = 'export_error',
    super.cause,
  });
}
