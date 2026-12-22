import 'dart:convert';
import 'dart:io';

import 'package:amitas/core/error/failure.dart';
import 'package:amitas/core/result/result.dart';
import 'package:amitas/features/user_profile/domain/entities/user_profile.dart';
import 'package:amitas/features/user_profile/domain/repositories/user_profile_repository.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Offline file-backed [UserProfileRepository] storing a tiny JSON file inside
/// the app's private documents directory.
final class LocalFileUserProfileRepository implements UserProfileRepository {
  /// Creates a [LocalFileUserProfileRepository].
  const LocalFileUserProfileRepository({
    Future<Directory> Function()? directoryProvider,
  }) : _directoryProvider = directoryProvider;

  static const String _fileName = 'amitas_user_profile.json';

  final Future<Directory> Function()? _directoryProvider;

  Future<File> _profileFile() async {
    final provider = _directoryProvider ?? getApplicationDocumentsDirectory;
    final dir = await provider();
    return File(p.join(dir.path, _fileName));
  }

  @override
  Future<Result<UserProfile?, Failure>> loadProfile() async {
    try {
      final file = await _profileFile();
      if (!file.existsSync()) {
        return const Success(null);
      }
      final raw = await file.readAsString();
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, Object?>) {
        return const Success(null);
      }
      final name = (decoded['name'] as String?)?.trim() ?? '';
      if (name.isEmpty) {
        return const Success(null);
      }
      final colorIndex = (decoded['colorIndex'] as num?)?.toInt() ?? 0;
      return Success(UserProfile(name: name, colorIndex: colorIndex));
    } on Object catch (error) {
      return Err(
        StorageFailure(
          message: 'No se pudo leer tu perfil local.',
          code: 'user_profile_load_failed',
          cause: error,
        ),
      );
    }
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
    try {
      final file = await _profileFile();
      final payload = jsonEncode(<String, Object?>{
        'name': cleanName,
        'colorIndex': profile.colorIndex,
      });
      await file.writeAsString(payload, flush: true);
      return const Success(null);
    } on Object catch (error) {
      return Err(
        StorageFailure(
          message: 'No se pudo guardar tu perfil en local.',
          code: 'user_profile_save_failed',
          cause: error,
        ),
      );
    }
  }
}
