import 'package:meta/meta.dart';

/// Represents a diner participating in splitting a bill.
///
/// Uses a short public [id] (e.g. `p_1`, `p_2`) decoupled from any private
/// P2P transport identity (`clientId`), and stores [colorIndex] as a pure
/// domain integer instead of coupling to Flutter UI color types.
@immutable
final class Participant {
  /// Creates an immutable [Participant].
  const Participant({
    required this.id,
    required this.name,
    required this.colorIndex,
    this.isHost = false,
  });

  /// Public identifier safe to broadcast across the table (e.g. `p_1`).
  final String id;

  /// Display name chosen for this diner.
  final String name;

  /// Index into the presentation avatar color palette.
  final int colorIndex;

  /// Whether this participant is the local host of the bill session.
  final bool isHost;

  /// Returns 1 or 2 uppercase initials derived from [name].
  String get initials {
    final words = name
        .trim()
        .split(RegExp(r'\s+'))
        .where((word) => word.isNotEmpty)
        .toList(growable: false);
    if (words.isEmpty) return '?';
    final first = String.fromCharCode(words.first.runes.first);
    if (words.length == 1) {
      return first.toUpperCase();
    }
    final second = String.fromCharCode(words[1].runes.first);
    return '$first$second'.toUpperCase();
  }

  /// Returns a copy of this participant with the provided fields updated.
  Participant copyWith({
    String? id,
    String? name,
    int? colorIndex,
    bool? isHost,
  }) {
    return Participant(
      id: id ?? this.id,
      name: name ?? this.name,
      colorIndex: colorIndex ?? this.colorIndex,
      isHost: isHost ?? this.isHost,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is Participant &&
        other.id == id &&
        other.name == name &&
        other.colorIndex == colorIndex &&
        other.isHost == isHost;
  }

  @override
  int get hashCode => Object.hash(id, name, colorIndex, isHost);

  @override
  String toString() =>
      'Participant(id: $id, name: $name, colorIndex: $colorIndex, '
      'isHost: $isHost)';
}
