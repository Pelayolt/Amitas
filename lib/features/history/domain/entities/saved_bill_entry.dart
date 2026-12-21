import 'package:amitas/core/money/money.dart';
import 'package:meta/meta.dart';

/// Lightweight metadata entry displayed in the offline bill history list.
@immutable
final class SavedBillEntry {
  /// Creates a [SavedBillEntry].
  const SavedBillEntry({
    required this.id,
    required this.title,
    required this.createdAt,
    required this.grandTotal,
    required this.participantCount,
    required this.itemCount,
    required this.isLocked,
  });

  /// Unique identifier of the saved bill.
  final String id;

  /// Display title of the restaurant or receipt.
  final String title;

  /// Creation timestamp.
  final DateTime createdAt;

  /// Exact total amount of the bill at the time it was saved.
  final Money grandTotal;

  /// Number of diners participating in the bill.
  final int participantCount;

  /// Number of receipt items in the bill.
  final int itemCount;

  /// Whether the bill was locked when saved.
  final bool isLocked;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is SavedBillEntry &&
        other.id == id &&
        other.title == title &&
        other.createdAt == createdAt &&
        other.grandTotal == grandTotal &&
        other.participantCount == participantCount &&
        other.itemCount == itemCount &&
        other.isLocked == isLocked;
  }

  @override
  int get hashCode => Object.hash(
        id,
        title,
        createdAt,
        grandTotal,
        participantCount,
        itemCount,
        isLocked,
      );

  @override
  String toString() =>
      'SavedBillEntry(id: $id, title: $title, total: $grandTotal)';
}
