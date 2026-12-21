import 'package:amitas/core/error/failure.dart';
import 'package:meta/meta.dart';

/// Represents the outcome of an operation that can either succeed with a
/// [Success] value of type [T] or fail with an [Err] containing [F].
@immutable
sealed class Result<T, F extends Failure> {
  /// Creates a [Result].
  const Result();

  /// Whether this result holds a [Success] value.
  bool get isSuccess => this is Success<T, F>;

  /// Whether this result holds an [Err] failure.
  bool get isFailure => this is Err<T, F>;

  /// Returns the success value if present, or `null` otherwise.
  T? get valueOrNull => switch (this) {
        Success(:final value) => value,
        Err() => null,
      };

  /// Returns the failure if present, or `null` otherwise.
  F? get failureOrNull => switch (this) {
        Success() => null,
        Err(:final failure) => failure,
      };

  /// Exhaustively handles both success and failure cases.
  R fold<R>({
    required R Function(T value) onSuccess,
    required R Function(F failure) onFailure,
  }) {
    return switch (this) {
      Success(:final value) => onSuccess(value),
      Err(:final failure) => onFailure(failure),
    };
  }

  /// Transforms the success value while preserving any [Err] failure.
  Result<R, F> map<R>(R Function(T value) transform) {
    return switch (this) {
      Success(:final value) => Success<R, F>(transform(value)),
      Err(:final failure) => Err<R, F>(failure),
    };
  }

  /// Chains another [Result]-returning operation on the success value.
  Result<R, F> flatMap<R>(Result<R, F> Function(T value) transform) {
    return switch (this) {
      Success(:final value) => transform(value),
      Err(:final failure) => Err<R, F>(failure),
    };
  }

  /// Transforms the failure value while preserving any [Success] value.
  Result<T, E> mapFailure<E extends Failure>(E Function(F failure) transform) {
    return switch (this) {
      Success(:final value) => Success<T, E>(value),
      Err(:final failure) => Err<T, E>(transform(failure)),
    };
  }

  /// Returns the success value or computes a fallback from the failure.
  T getOrElse(T Function(F failure) fallback) {
    return switch (this) {
      Success(:final value) => value,
      Err(:final failure) => fallback(failure),
    };
  }
}

/// Successful outcome wrapping [value].
final class Success<T, F extends Failure> extends Result<T, F> {
  /// Creates a [Success] holding [value].
  const Success(this.value);

  /// The successful return value.
  final T value;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is Success<T, F> && other.value == value;
  }

  @override
  int get hashCode => Object.hash(Success, value);

  @override
  String toString() => 'Success($value)';
}

/// Failed outcome wrapping a typed [failure].
final class Err<T, F extends Failure> extends Result<T, F> {
  /// Creates an [Err] holding [failure].
  const Err(this.failure);

  /// The typed failure explaining why the operation failed.
  final F failure;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is Err<T, F> && other.failure == failure;
  }

  @override
  int get hashCode => Object.hash(Err, failure);

  @override
  String toString() => 'Err($failure)';
}
