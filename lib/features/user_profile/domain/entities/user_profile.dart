import 'package:amitas/features/bill_splitter/domain/entities/participant.dart';
import 'package:meta/meta.dart';

/// Local-only host diner identity stored on-device so every new bill
/// automatically includes the user as the default host participant.
///
/// 100 % pure Dart, zero cloud accounts, zero registration.
@immutable
final class UserProfile {
  /// Creates an immutable [UserProfile].
  const UserProfile({
    required this.name,
    this.colorIndex = 0,
  });

  /// Display name shown on the table (e.g. `Pelayo`).
  final String name;

  /// Deterministic index into the app's avatar color palette.
  final int colorIndex;

  /// One- or two-letter uppercase initials derived from [name].
  String get initials {
    final parts = name
        .trim()
        .split(RegExp(r'\s+'))
        .where((p) => p.isNotEmpty)
        .toList(growable: false);
    if (parts.isEmpty) return '?';
    if (parts.length == 1) {
      return parts.first.substring(0, 1).toUpperCase();
    }
    return '${parts.first[0]}${parts[1][0]}'.toUpperCase();
  }

  /// Creates the default host [Participant] injected into every new bill.
  Participant toHostParticipant({String id = 'p_1'}) {
    return Participant(
      id: id,
      name: name.trim(),
      colorIndex: colorIndex,
      isHost: true,
    );
  }

  /// Returns a copy with updated fields.
  UserProfile copyWith({
    String? name,
    int? colorIndex,
  }) {
    return UserProfile(
      name: name ?? this.name,
      colorIndex: colorIndex ?? this.colorIndex,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is UserProfile &&
        other.name == name &&
        other.colorIndex == colorIndex;
  }

  @override
  int get hashCode => Object.hash(name, colorIndex);

  @override
  String toString() => 'UserProfile(name: $name, colorIndex: $colorIndex)';
}
