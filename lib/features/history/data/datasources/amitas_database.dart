import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

part 'amitas_database.g.dart';

/// SQLite table storing saved offline bills with indexed metadata columns and
/// an atomic JSON payload for the full `Bill` aggregate.
class StoredBills extends Table {
  /// Unique bill identifier (primary key).
  TextColumn get id => text()();

  /// Restaurant or bill display title.
  TextColumn get title => text()();

  /// Three-letter ISO 4217 currency code.
  TextColumn get currencyCode => text().withLength(min: 3, max: 3)();

  /// Creation timestamp in UTC epoch milliseconds.
  IntColumn get createdAtEpochMs => integer()();

  /// Last saved timestamp in UTC epoch milliseconds.
  IntColumn get updatedAtEpochMs => integer()();

  /// Exact resolved bill total in cents.
  IntColumn get grandTotalCents => integer()();

  /// Number of diners in the bill.
  IntColumn get participantCount => integer()();

  /// Number of receipt line items in the bill.
  IntColumn get itemCount => integer()();

  /// Whether the bill is currently locked.
  BoolColumn get isLocked => boolean().withDefault(const Constant(false))();

  /// Full serialized JSON representation of the `Bill` aggregate.
  TextColumn get payloadJson => text()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Offline Drift/SQLite database for A Mitas local bill history.
@DriftDatabase(tables: [StoredBills])
class AmitasDatabase extends _$AmitasDatabase {
  /// Creates an [AmitasDatabase] backed by the provided [QueryExecutor].
  ///
  /// Defaults to an on-device SQLite file in the app documents directory;
  /// tests can pass `NativeDatabase.memory()`.
  AmitasDatabase([QueryExecutor? executor])
      : super(executor ?? _openConnection());

  @override
  int get schemaVersion => 1;

  /// Inserts or updates a stored bill atomically.
  Future<void> upsertStoredBill(StoredBillsCompanion companion) {
    return into(storedBills).insertOnConflictUpdate(companion);
  }

  /// Fetches all stored bills ordered from most recently created to oldest.
  Future<List<StoredBill>> fetchAllOrdered() {
    return (select(storedBills)
          ..orderBy([
            (table) => OrderingTerm.desc(table.createdAtEpochMs),
            (table) => OrderingTerm.desc(table.updatedAtEpochMs),
          ]))
        .get();
  }

  /// Finds a single stored bill row by [billId], or returns `null`.
  Future<StoredBill?> findById(String billId) {
    return (select(storedBills)..where((table) => table.id.equals(billId)))
        .getSingleOrNull();
  }

  /// Deletes the stored bill identified by [billId].
  Future<int> deleteById(String billId) {
    return (delete(storedBills)..where((table) => table.id.equals(billId)))
        .go();
  }

  static LazyDatabase _openConnection() {
    return LazyDatabase(() async {
      final dbFolder = await getApplicationDocumentsDirectory();
      final file = File(p.join(dbFolder.path, 'amitas_history.sqlite'));
      return NativeDatabase.createInBackground(file);
    });
  }
}
