import 'dart:io';

import 'package:amitas/features/user_profile/data/repositories/local_file_user_profile_repository.dart';
import 'package:amitas/features/user_profile/domain/entities/user_profile.dart';
import 'package:amitas/features/user_profile/presentation/cubit/user_profile_cubit.dart';
import 'package:amitas/features/user_profile/presentation/cubit/user_profile_state.dart';
import 'package:test/test.dart';

void main() {
  group('UserProfile + LocalFileUserProfileRepository + UserProfileCubit', () {
    late Directory tempDir;
    late LocalFileUserProfileRepository repo;

    setUp(() {
      tempDir = Directory.systemTemp.createTempSync('amitas_profile_test_');
      repo = LocalFileUserProfileRepository(
        directoryProvider: () async => tempDir,
      );
    });

    tearDown(() {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    test('persists local display name and color across sessions offline',
        () async {
      final cubit1 = UserProfileCubit(repository: repo);
      await cubit1.loadProfile();
      expect(cubit1.state, const UserProfileUnset());

      final saved = await cubit1.saveProfile(name: '  Pelayo  ', colorIndex: 4);
      expect(saved, isTrue);
      expect(
        cubit1.state,
        const UserProfileReady(UserProfile(name: 'Pelayo', colorIndex: 4)),
      );
      await cubit1.close();

      // Re-open in a fresh Cubit instance (simulating app restart)
      final cubit2 = UserProfileCubit(repository: repo);
      await cubit2.loadProfile();
      expect(
        cubit2.state,
        const UserProfileReady(UserProfile(name: 'Pelayo', colorIndex: 4)),
      );
      final hostDiner = cubit2.currentProfile!.toHostParticipant();
      expect(hostDiner.id, 'p_1');
      expect(hostDiner.name, 'Pelayo');
      expect(hostDiner.colorIndex, 4);
      expect(hostDiner.isHost, isTrue);
      await cubit2.close();
    });

    test('rejects blank user profile name without saving', () async {
      final cubit = UserProfileCubit(repository: repo);
      await cubit.loadProfile();
      final saved = await cubit.saveProfile(name: '   ', colorIndex: 0);
      expect(saved, isFalse);
      expect(cubit.state, const UserProfileUnset());
      await cubit.close();
    });
  });
}
