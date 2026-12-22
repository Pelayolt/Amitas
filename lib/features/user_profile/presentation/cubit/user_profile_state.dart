import 'package:amitas/features/user_profile/domain/entities/user_profile.dart';
import 'package:meta/meta.dart';

/// Immutable UDF states for the local host [UserProfile].
@immutable
sealed class UserProfileState {
  /// Creates a [UserProfileState].
  const UserProfileState();
}

/// Reading the local profile file on app start.
final class UserProfileLoading extends UserProfileState {
  /// Creates a [UserProfileLoading].
  const UserProfileLoading();
}

/// No local profile exists yet; prompts the user once for their display name.
final class UserProfileUnset extends UserProfileState {
  /// Creates a [UserProfileUnset].
  const UserProfileUnset();
}

/// Local profile ready and automatically injected into every new bill.
final class UserProfileReady extends UserProfileState {
  /// Creates a [UserProfileReady].
  const UserProfileReady(this.profile);

  /// Active host diner profile.
  final UserProfile profile;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is UserProfileReady && other.profile == profile;
  }

  @override
  int get hashCode => profile.hashCode;
}
