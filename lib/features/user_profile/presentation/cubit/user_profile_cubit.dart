import 'package:amitas/core/result/result.dart';
import 'package:amitas/features/user_profile/domain/entities/user_profile.dart';
import 'package:amitas/features/user_profile/domain/repositories/user_profile_repository.dart';
import 'package:amitas/features/user_profile/presentation/cubit/user_profile_state.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// BLoC Cubit loading and updating the local on-device [UserProfile].
final class UserProfileCubit extends Cubit<UserProfileState> {
  /// Creates a [UserProfileCubit].
  UserProfileCubit({required UserProfileRepository repository})
      : _repository = repository,
        super(const UserProfileLoading());

  final UserProfileRepository _repository;

  /// Currently configured profile, or `null` if not set yet.
  UserProfile? get currentProfile => switch (state) {
        UserProfileReady(:final profile) => profile,
        _ => null,
      };

  /// Loads any persisted profile from local storage.
  Future<void> loadProfile() async {
    final result = await _repository.loadProfile();
    switch (result) {
      case Success(:final value) when value != null:
        emit(UserProfileReady(value));
      case Success() || Err():
        emit(const UserProfileUnset());
    }
  }

  /// Validates and saves the user's local display [name] and [colorIndex].
  Future<bool> saveProfile({
    required String name,
    required int colorIndex,
  }) async {
    final cleanName = name.trim();
    if (cleanName.isEmpty) return false;

    final profile = UserProfile(name: cleanName, colorIndex: colorIndex);
    final result = await _repository.saveProfile(profile);
    if (result.isSuccess) {
      emit(UserProfileReady(profile));
      return true;
    }
    return false;
  }
}
