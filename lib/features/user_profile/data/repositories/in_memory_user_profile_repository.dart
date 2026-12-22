import 'package:amitas/core/error/failure.dart';
import 'package:amitas/core/result/result.dart';
import 'package:amitas/features/user_profile/domain/entities/user_profile.dart';
import 'package:amitas/features/user_profile/domain/repositories/user_profile_repository.dart';

/// In-memory [UserProfileRepository] for headless unit/widget tests.
final class InMemoryUserProfileRepository implements UserProfileRepository {
  /// Creates an [InMemoryUserProfileRepository] optionally pre-seeded with
  /// [initialProfile].
  InMemoryUserProfileRepository({UserProfile? initialProfile})
      : _profile = initialProfile;

  UserProfile? _profile;

  @override
  Future<Result<UserProfile?, Failure>> loadProfile() async {
    return Success(_profile);
  }

  @override
  Future<Result<void, Failure>> saveProfile(UserProfile profile) async {
    final cleanName = profile.name.trim();
    if (cleanName.isEmpty) {
      return const Err(
        ValidationFailure(
          message: 'Introduce un nombre válido para tu perfil.',
          code: 'empty_user_profile_name',
        ),
      );
    }
    _profile = profile.copyWith(name: cleanName);
    return const Success(null);
  }
}
