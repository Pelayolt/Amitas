import 'package:amitas/core/error/failure.dart';
import 'package:amitas/core/result/result.dart';
import 'package:amitas/features/user_profile/domain/entities/user_profile.dart';

/// Local persistence contract for the host user's on-device display profile.
abstract interface class UserProfileRepository {
  /// Loads the saved [UserProfile], or `Success(null)` on first launch.
  Future<Result<UserProfile?, Failure>> loadProfile();

  /// Persists [profile] locally on-device.
  Future<Result<void, Failure>> saveProfile(UserProfile profile);
}
