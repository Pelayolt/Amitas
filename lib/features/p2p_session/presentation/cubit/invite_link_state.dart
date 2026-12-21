import 'package:amitas/core/error/failure.dart';
import 'package:amitas/features/p2p_session/domain/entities/guest_invite_link.dart';
import 'package:meta/meta.dart';

/// Immutable UDF states for generating and sharing the stateless table QR link.
@immutable
sealed class InviteLinkState {
  /// Creates an [InviteLinkState].
  const InviteLinkState();
}

/// Initial state before an invite link has been generated.
final class InviteLinkInitial extends InviteLinkState {
  /// Creates an [InviteLinkInitial].
  const InviteLinkInitial();
}

/// Ready state holding the generated [link] and active [baseUrl].
final class InviteLinkReady extends InviteLinkState {
  /// Creates an [InviteLinkReady].
  const InviteLinkReady({
    required this.link,
    required this.baseUrl,
    this.transientNotice,
    this.transientError,
  });

  /// Generated stateless invite link & QR payload.
  final GuestInviteLink link;

  /// Base static GitHub Pages URL used to construct [link].
  final String baseUrl;

  /// Optional one-shot confirmation message for UI feedback.
  final String? transientNotice;

  /// Optional one-shot failure message for UI feedback.
  final Failure? transientError;

  /// Returns an updated copy of this state.
  InviteLinkReady copyWith({
    GuestInviteLink? link,
    String? baseUrl,
    String? transientNotice,
    bool clearTransientNotice = false,
    Failure? transientError,
    bool clearTransientError = false,
  }) {
    return InviteLinkReady(
      link: link ?? this.link,
      baseUrl: baseUrl ?? this.baseUrl,
      transientNotice: clearTransientNotice
          ? null
          : (transientNotice ?? this.transientNotice),
      transientError:
          clearTransientError ? null : (transientError ?? this.transientError),
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is InviteLinkReady &&
        other.link == link &&
        other.baseUrl == baseUrl &&
        other.transientNotice == transientNotice &&
        other.transientError == transientError;
  }

  @override
  int get hashCode =>
      Object.hash(link, baseUrl, transientNotice, transientError);
}

/// Error state when the bill cannot be encoded into a valid QR invite link.
final class InviteLinkError extends InviteLinkState {
  /// Creates an [InviteLinkError].
  const InviteLinkError({
    required this.failure,
    required this.baseUrl,
  });

  /// Typed failure explaining why link generation failed.
  final Failure failure;

  /// Last configured GitHub Pages base URL.
  final String baseUrl;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is InviteLinkError &&
        other.failure == failure &&
        other.baseUrl == baseUrl;
  }

  @override
  int get hashCode => Object.hash(failure, baseUrl);
}
