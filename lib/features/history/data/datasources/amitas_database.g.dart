// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'amitas_database.dart';

// ignore_for_file: type=lint
class $StoredBillsTable extends StoredBills
    with TableInfo<$StoredBillsTable, StoredBill> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $StoredBillsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
      'id', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _titleMeta = const VerificationMeta('title');
  @override
  late final GeneratedColumn<String> title = GeneratedColumn<String>(
      'title', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _currencyCodeMeta =
      const VerificationMeta('currencyCode');
  @override
  late final GeneratedColumn<String> currencyCode = GeneratedColumn<String>(
      'currency_code', aliasedName, false,
      additionalChecks:
          GeneratedColumn.checkTextLength(minTextLength: 3, maxTextLength: 3),
      type: DriftSqlType.string,
      requiredDuringInsert: true);
  static const VerificationMeta _createdAtEpochMsMeta =
      const VerificationMeta('createdAtEpochMs');
  @override
  late final GeneratedColumn<int> createdAtEpochMs = GeneratedColumn<int>(
      'created_at_epoch_ms', aliasedName, false,
      type: DriftSqlType.int, requiredDuringInsert: true);
  static const VerificationMeta _updatedAtEpochMsMeta =
      const VerificationMeta('updatedAtEpochMs');
  @override
  late final GeneratedColumn<int> updatedAtEpochMs = GeneratedColumn<int>(
      'updated_at_epoch_ms', aliasedName, false,
      type: DriftSqlType.int, requiredDuringInsert: true);
  static const VerificationMeta _grandTotalCentsMeta =
      const VerificationMeta('grandTotalCents');
  @override
  late final GeneratedColumn<int> grandTotalCents = GeneratedColumn<int>(
      'grand_total_cents', aliasedName, false,
      type: DriftSqlType.int, requiredDuringInsert: true);
  static const VerificationMeta _participantCountMeta =
      const VerificationMeta('participantCount');
  @override
  late final GeneratedColumn<int> participantCount = GeneratedColumn<int>(
      'participant_count', aliasedName, false,
      type: DriftSqlType.int, requiredDuringInsert: true);
  static const VerificationMeta _itemCountMeta =
      const VerificationMeta('itemCount');
  @override
  late final GeneratedColumn<int> itemCount = GeneratedColumn<int>(
      'item_count', aliasedName, false,
      type: DriftSqlType.int, requiredDuringInsert: true);
  static const VerificationMeta _isLockedMeta =
      const VerificationMeta('isLocked');
  @override
  late final GeneratedColumn<bool> isLocked = GeneratedColumn<bool>(
      'is_locked', aliasedName, false,
      type: DriftSqlType.bool,
      requiredDuringInsert: false,
      defaultConstraints:
          GeneratedColumn.constraintIsAlways('CHECK ("is_locked" IN (0, 1))'),
      defaultValue: const Constant(false));
  static const VerificationMeta _payloadJsonMeta =
      const VerificationMeta('payloadJson');
  @override
  late final GeneratedColumn<String> payloadJson = GeneratedColumn<String>(
      'payload_json', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  @override
  List<GeneratedColumn> get $columns => [
        id,
        title,
        currencyCode,
        createdAtEpochMs,
        updatedAtEpochMs,
        grandTotalCents,
        participantCount,
        itemCount,
        isLocked,
        payloadJson
      ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'stored_bills';
  @override
  VerificationContext validateIntegrity(Insertable<StoredBill> instance,
      {bool isInserting = false}) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('title')) {
      context.handle(
          _titleMeta, title.isAcceptableOrUnknown(data['title']!, _titleMeta));
    } else if (isInserting) {
      context.missing(_titleMeta);
    }
    if (data.containsKey('currency_code')) {
      context.handle(
          _currencyCodeMeta,
          currencyCode.isAcceptableOrUnknown(
              data['currency_code']!, _currencyCodeMeta));
    } else if (isInserting) {
      context.missing(_currencyCodeMeta);
    }
    if (data.containsKey('created_at_epoch_ms')) {
      context.handle(
          _createdAtEpochMsMeta,
          createdAtEpochMs.isAcceptableOrUnknown(
              data['created_at_epoch_ms']!, _createdAtEpochMsMeta));
    } else if (isInserting) {
      context.missing(_createdAtEpochMsMeta);
    }
    if (data.containsKey('updated_at_epoch_ms')) {
      context.handle(
          _updatedAtEpochMsMeta,
          updatedAtEpochMs.isAcceptableOrUnknown(
              data['updated_at_epoch_ms']!, _updatedAtEpochMsMeta));
    } else if (isInserting) {
      context.missing(_updatedAtEpochMsMeta);
    }
    if (data.containsKey('grand_total_cents')) {
      context.handle(
          _grandTotalCentsMeta,
          grandTotalCents.isAcceptableOrUnknown(
              data['grand_total_cents']!, _grandTotalCentsMeta));
    } else if (isInserting) {
      context.missing(_grandTotalCentsMeta);
    }
    if (data.containsKey('participant_count')) {
      context.handle(
          _participantCountMeta,
          participantCount.isAcceptableOrUnknown(
              data['participant_count']!, _participantCountMeta));
    } else if (isInserting) {
      context.missing(_participantCountMeta);
    }
    if (data.containsKey('item_count')) {
      context.handle(_itemCountMeta,
          itemCount.isAcceptableOrUnknown(data['item_count']!, _itemCountMeta));
    } else if (isInserting) {
      context.missing(_itemCountMeta);
    }
    if (data.containsKey('is_locked')) {
      context.handle(_isLockedMeta,
          isLocked.isAcceptableOrUnknown(data['is_locked']!, _isLockedMeta));
    }
    if (data.containsKey('payload_json')) {
      context.handle(
          _payloadJsonMeta,
          payloadJson.isAcceptableOrUnknown(
              data['payload_json']!, _payloadJsonMeta));
    } else if (isInserting) {
      context.missing(_payloadJsonMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  StoredBill map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return StoredBill(
      id: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}id'])!,
      title: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}title'])!,
      currencyCode: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}currency_code'])!,
      createdAtEpochMs: attachedDatabase.typeMapping.read(
          DriftSqlType.int, data['${effectivePrefix}created_at_epoch_ms'])!,
      updatedAtEpochMs: attachedDatabase.typeMapping.read(
          DriftSqlType.int, data['${effectivePrefix}updated_at_epoch_ms'])!,
      grandTotalCents: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}grand_total_cents'])!,
      participantCount: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}participant_count'])!,
      itemCount: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}item_count'])!,
      isLocked: attachedDatabase.typeMapping
          .read(DriftSqlType.bool, data['${effectivePrefix}is_locked'])!,
      payloadJson: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}payload_json'])!,
    );
  }

  @override
  $StoredBillsTable createAlias(String alias) {
    return $StoredBillsTable(attachedDatabase, alias);
  }
}

class StoredBill extends DataClass implements Insertable<StoredBill> {
  /// Unique bill identifier (primary key).
  final String id;

  /// Restaurant or bill display title.
  final String title;

  /// Three-letter ISO 4217 currency code.
  final String currencyCode;

  /// Creation timestamp in UTC epoch milliseconds.
  final int createdAtEpochMs;

  /// Last saved timestamp in UTC epoch milliseconds.
  final int updatedAtEpochMs;

  /// Exact resolved bill total in cents.
  final int grandTotalCents;

  /// Number of diners in the bill.
  final int participantCount;

  /// Number of receipt line items in the bill.
  final int itemCount;

  /// Whether the bill is currently locked.
  final bool isLocked;

  /// Full serialized JSON representation of the `Bill` aggregate.
  final String payloadJson;
  const StoredBill(
      {required this.id,
      required this.title,
      required this.currencyCode,
      required this.createdAtEpochMs,
      required this.updatedAtEpochMs,
      required this.grandTotalCents,
      required this.participantCount,
      required this.itemCount,
      required this.isLocked,
      required this.payloadJson});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['title'] = Variable<String>(title);
    map['currency_code'] = Variable<String>(currencyCode);
    map['created_at_epoch_ms'] = Variable<int>(createdAtEpochMs);
    map['updated_at_epoch_ms'] = Variable<int>(updatedAtEpochMs);
    map['grand_total_cents'] = Variable<int>(grandTotalCents);
    map['participant_count'] = Variable<int>(participantCount);
    map['item_count'] = Variable<int>(itemCount);
    map['is_locked'] = Variable<bool>(isLocked);
    map['payload_json'] = Variable<String>(payloadJson);
    return map;
  }

  StoredBillsCompanion toCompanion(bool nullToAbsent) {
    return StoredBillsCompanion(
      id: Value(id),
      title: Value(title),
      currencyCode: Value(currencyCode),
      createdAtEpochMs: Value(createdAtEpochMs),
      updatedAtEpochMs: Value(updatedAtEpochMs),
      grandTotalCents: Value(grandTotalCents),
      participantCount: Value(participantCount),
      itemCount: Value(itemCount),
      isLocked: Value(isLocked),
      payloadJson: Value(payloadJson),
    );
  }

  factory StoredBill.fromJson(Map<String, dynamic> json,
      {ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return StoredBill(
      id: serializer.fromJson<String>(json['id']),
      title: serializer.fromJson<String>(json['title']),
      currencyCode: serializer.fromJson<String>(json['currencyCode']),
      createdAtEpochMs: serializer.fromJson<int>(json['createdAtEpochMs']),
      updatedAtEpochMs: serializer.fromJson<int>(json['updatedAtEpochMs']),
      grandTotalCents: serializer.fromJson<int>(json['grandTotalCents']),
      participantCount: serializer.fromJson<int>(json['participantCount']),
      itemCount: serializer.fromJson<int>(json['itemCount']),
      isLocked: serializer.fromJson<bool>(json['isLocked']),
      payloadJson: serializer.fromJson<String>(json['payloadJson']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'title': serializer.toJson<String>(title),
      'currencyCode': serializer.toJson<String>(currencyCode),
      'createdAtEpochMs': serializer.toJson<int>(createdAtEpochMs),
      'updatedAtEpochMs': serializer.toJson<int>(updatedAtEpochMs),
      'grandTotalCents': serializer.toJson<int>(grandTotalCents),
      'participantCount': serializer.toJson<int>(participantCount),
      'itemCount': serializer.toJson<int>(itemCount),
      'isLocked': serializer.toJson<bool>(isLocked),
      'payloadJson': serializer.toJson<String>(payloadJson),
    };
  }

  StoredBill copyWith(
          {String? id,
          String? title,
          String? currencyCode,
          int? createdAtEpochMs,
          int? updatedAtEpochMs,
          int? grandTotalCents,
          int? participantCount,
          int? itemCount,
          bool? isLocked,
          String? payloadJson}) =>
      StoredBill(
        id: id ?? this.id,
        title: title ?? this.title,
        currencyCode: currencyCode ?? this.currencyCode,
        createdAtEpochMs: createdAtEpochMs ?? this.createdAtEpochMs,
        updatedAtEpochMs: updatedAtEpochMs ?? this.updatedAtEpochMs,
        grandTotalCents: grandTotalCents ?? this.grandTotalCents,
        participantCount: participantCount ?? this.participantCount,
        itemCount: itemCount ?? this.itemCount,
        isLocked: isLocked ?? this.isLocked,
        payloadJson: payloadJson ?? this.payloadJson,
      );
  StoredBill copyWithCompanion(StoredBillsCompanion data) {
    return StoredBill(
      id: data.id.present ? data.id.value : this.id,
      title: data.title.present ? data.title.value : this.title,
      currencyCode: data.currencyCode.present
          ? data.currencyCode.value
          : this.currencyCode,
      createdAtEpochMs: data.createdAtEpochMs.present
          ? data.createdAtEpochMs.value
          : this.createdAtEpochMs,
      updatedAtEpochMs: data.updatedAtEpochMs.present
          ? data.updatedAtEpochMs.value
          : this.updatedAtEpochMs,
      grandTotalCents: data.grandTotalCents.present
          ? data.grandTotalCents.value
          : this.grandTotalCents,
      participantCount: data.participantCount.present
          ? data.participantCount.value
          : this.participantCount,
      itemCount: data.itemCount.present ? data.itemCount.value : this.itemCount,
      isLocked: data.isLocked.present ? data.isLocked.value : this.isLocked,
      payloadJson:
          data.payloadJson.present ? data.payloadJson.value : this.payloadJson,
    );
  }

  @override
  String toString() {
    return (StringBuffer('StoredBill(')
          ..write('id: $id, ')
          ..write('title: $title, ')
          ..write('currencyCode: $currencyCode, ')
          ..write('createdAtEpochMs: $createdAtEpochMs, ')
          ..write('updatedAtEpochMs: $updatedAtEpochMs, ')
          ..write('grandTotalCents: $grandTotalCents, ')
          ..write('participantCount: $participantCount, ')
          ..write('itemCount: $itemCount, ')
          ..write('isLocked: $isLocked, ')
          ..write('payloadJson: $payloadJson')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
      id,
      title,
      currencyCode,
      createdAtEpochMs,
      updatedAtEpochMs,
      grandTotalCents,
      participantCount,
      itemCount,
      isLocked,
      payloadJson);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is StoredBill &&
          other.id == this.id &&
          other.title == this.title &&
          other.currencyCode == this.currencyCode &&
          other.createdAtEpochMs == this.createdAtEpochMs &&
          other.updatedAtEpochMs == this.updatedAtEpochMs &&
          other.grandTotalCents == this.grandTotalCents &&
          other.participantCount == this.participantCount &&
          other.itemCount == this.itemCount &&
          other.isLocked == this.isLocked &&
          other.payloadJson == this.payloadJson);
}

class StoredBillsCompanion extends UpdateCompanion<StoredBill> {
  final Value<String> id;
  final Value<String> title;
  final Value<String> currencyCode;
  final Value<int> createdAtEpochMs;
  final Value<int> updatedAtEpochMs;
  final Value<int> grandTotalCents;
  final Value<int> participantCount;
  final Value<int> itemCount;
  final Value<bool> isLocked;
  final Value<String> payloadJson;
  final Value<int> rowid;
  const StoredBillsCompanion({
    this.id = const Value.absent(),
    this.title = const Value.absent(),
    this.currencyCode = const Value.absent(),
    this.createdAtEpochMs = const Value.absent(),
    this.updatedAtEpochMs = const Value.absent(),
    this.grandTotalCents = const Value.absent(),
    this.participantCount = const Value.absent(),
    this.itemCount = const Value.absent(),
    this.isLocked = const Value.absent(),
    this.payloadJson = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  StoredBillsCompanion.insert({
    required String id,
    required String title,
    required String currencyCode,
    required int createdAtEpochMs,
    required int updatedAtEpochMs,
    required int grandTotalCents,
    required int participantCount,
    required int itemCount,
    this.isLocked = const Value.absent(),
    required String payloadJson,
    this.rowid = const Value.absent(),
  })  : id = Value(id),
        title = Value(title),
        currencyCode = Value(currencyCode),
        createdAtEpochMs = Value(createdAtEpochMs),
        updatedAtEpochMs = Value(updatedAtEpochMs),
        grandTotalCents = Value(grandTotalCents),
        participantCount = Value(participantCount),
        itemCount = Value(itemCount),
        payloadJson = Value(payloadJson);
  static Insertable<StoredBill> custom({
    Expression<String>? id,
    Expression<String>? title,
    Expression<String>? currencyCode,
    Expression<int>? createdAtEpochMs,
    Expression<int>? updatedAtEpochMs,
    Expression<int>? grandTotalCents,
    Expression<int>? participantCount,
    Expression<int>? itemCount,
    Expression<bool>? isLocked,
    Expression<String>? payloadJson,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (title != null) 'title': title,
      if (currencyCode != null) 'currency_code': currencyCode,
      if (createdAtEpochMs != null) 'created_at_epoch_ms': createdAtEpochMs,
      if (updatedAtEpochMs != null) 'updated_at_epoch_ms': updatedAtEpochMs,
      if (grandTotalCents != null) 'grand_total_cents': grandTotalCents,
      if (participantCount != null) 'participant_count': participantCount,
      if (itemCount != null) 'item_count': itemCount,
      if (isLocked != null) 'is_locked': isLocked,
      if (payloadJson != null) 'payload_json': payloadJson,
      if (rowid != null) 'rowid': rowid,
    });
  }

  StoredBillsCompanion copyWith(
      {Value<String>? id,
      Value<String>? title,
      Value<String>? currencyCode,
      Value<int>? createdAtEpochMs,
      Value<int>? updatedAtEpochMs,
      Value<int>? grandTotalCents,
      Value<int>? participantCount,
      Value<int>? itemCount,
      Value<bool>? isLocked,
      Value<String>? payloadJson,
      Value<int>? rowid}) {
    return StoredBillsCompanion(
      id: id ?? this.id,
      title: title ?? this.title,
      currencyCode: currencyCode ?? this.currencyCode,
      createdAtEpochMs: createdAtEpochMs ?? this.createdAtEpochMs,
      updatedAtEpochMs: updatedAtEpochMs ?? this.updatedAtEpochMs,
      grandTotalCents: grandTotalCents ?? this.grandTotalCents,
      participantCount: participantCount ?? this.participantCount,
      itemCount: itemCount ?? this.itemCount,
      isLocked: isLocked ?? this.isLocked,
      payloadJson: payloadJson ?? this.payloadJson,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (title.present) {
      map['title'] = Variable<String>(title.value);
    }
    if (currencyCode.present) {
      map['currency_code'] = Variable<String>(currencyCode.value);
    }
    if (createdAtEpochMs.present) {
      map['created_at_epoch_ms'] = Variable<int>(createdAtEpochMs.value);
    }
    if (updatedAtEpochMs.present) {
      map['updated_at_epoch_ms'] = Variable<int>(updatedAtEpochMs.value);
    }
    if (grandTotalCents.present) {
      map['grand_total_cents'] = Variable<int>(grandTotalCents.value);
    }
    if (participantCount.present) {
      map['participant_count'] = Variable<int>(participantCount.value);
    }
    if (itemCount.present) {
      map['item_count'] = Variable<int>(itemCount.value);
    }
    if (isLocked.present) {
      map['is_locked'] = Variable<bool>(isLocked.value);
    }
    if (payloadJson.present) {
      map['payload_json'] = Variable<String>(payloadJson.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('StoredBillsCompanion(')
          ..write('id: $id, ')
          ..write('title: $title, ')
          ..write('currencyCode: $currencyCode, ')
          ..write('createdAtEpochMs: $createdAtEpochMs, ')
          ..write('updatedAtEpochMs: $updatedAtEpochMs, ')
          ..write('grandTotalCents: $grandTotalCents, ')
          ..write('participantCount: $participantCount, ')
          ..write('itemCount: $itemCount, ')
          ..write('isLocked: $isLocked, ')
          ..write('payloadJson: $payloadJson, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

abstract class _$AmitasDatabase extends GeneratedDatabase {
  _$AmitasDatabase(QueryExecutor e) : super(e);
  $AmitasDatabaseManager get managers => $AmitasDatabaseManager(this);
  late final $StoredBillsTable storedBills = $StoredBillsTable(this);
  @override
  Iterable<TableInfo<Table, Object?>> get allTables =>
      allSchemaEntities.whereType<TableInfo<Table, Object?>>();
  @override
  List<DatabaseSchemaEntity> get allSchemaEntities => [storedBills];
}

typedef $$StoredBillsTableCreateCompanionBuilder = StoredBillsCompanion
    Function({
  required String id,
  required String title,
  required String currencyCode,
  required int createdAtEpochMs,
  required int updatedAtEpochMs,
  required int grandTotalCents,
  required int participantCount,
  required int itemCount,
  Value<bool> isLocked,
  required String payloadJson,
  Value<int> rowid,
});
typedef $$StoredBillsTableUpdateCompanionBuilder = StoredBillsCompanion
    Function({
  Value<String> id,
  Value<String> title,
  Value<String> currencyCode,
  Value<int> createdAtEpochMs,
  Value<int> updatedAtEpochMs,
  Value<int> grandTotalCents,
  Value<int> participantCount,
  Value<int> itemCount,
  Value<bool> isLocked,
  Value<String> payloadJson,
  Value<int> rowid,
});

class $$StoredBillsTableFilterComposer
    extends Composer<_$AmitasDatabase, $StoredBillsTable> {
  $$StoredBillsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
      column: $table.id, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get title => $composableBuilder(
      column: $table.title, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get currencyCode => $composableBuilder(
      column: $table.currencyCode, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get createdAtEpochMs => $composableBuilder(
      column: $table.createdAtEpochMs,
      builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get updatedAtEpochMs => $composableBuilder(
      column: $table.updatedAtEpochMs,
      builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get grandTotalCents => $composableBuilder(
      column: $table.grandTotalCents,
      builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get participantCount => $composableBuilder(
      column: $table.participantCount,
      builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get itemCount => $composableBuilder(
      column: $table.itemCount, builder: (column) => ColumnFilters(column));

  ColumnFilters<bool> get isLocked => $composableBuilder(
      column: $table.isLocked, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get payloadJson => $composableBuilder(
      column: $table.payloadJson, builder: (column) => ColumnFilters(column));
}

class $$StoredBillsTableOrderingComposer
    extends Composer<_$AmitasDatabase, $StoredBillsTable> {
  $$StoredBillsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
      column: $table.id, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get title => $composableBuilder(
      column: $table.title, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get currencyCode => $composableBuilder(
      column: $table.currencyCode,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get createdAtEpochMs => $composableBuilder(
      column: $table.createdAtEpochMs,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get updatedAtEpochMs => $composableBuilder(
      column: $table.updatedAtEpochMs,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get grandTotalCents => $composableBuilder(
      column: $table.grandTotalCents,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get participantCount => $composableBuilder(
      column: $table.participantCount,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get itemCount => $composableBuilder(
      column: $table.itemCount, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<bool> get isLocked => $composableBuilder(
      column: $table.isLocked, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get payloadJson => $composableBuilder(
      column: $table.payloadJson, builder: (column) => ColumnOrderings(column));
}

class $$StoredBillsTableAnnotationComposer
    extends Composer<_$AmitasDatabase, $StoredBillsTable> {
  $$StoredBillsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get title =>
      $composableBuilder(column: $table.title, builder: (column) => column);

  GeneratedColumn<String> get currencyCode => $composableBuilder(
      column: $table.currencyCode, builder: (column) => column);

  GeneratedColumn<int> get createdAtEpochMs => $composableBuilder(
      column: $table.createdAtEpochMs, builder: (column) => column);

  GeneratedColumn<int> get updatedAtEpochMs => $composableBuilder(
      column: $table.updatedAtEpochMs, builder: (column) => column);

  GeneratedColumn<int> get grandTotalCents => $composableBuilder(
      column: $table.grandTotalCents, builder: (column) => column);

  GeneratedColumn<int> get participantCount => $composableBuilder(
      column: $table.participantCount, builder: (column) => column);

  GeneratedColumn<int> get itemCount =>
      $composableBuilder(column: $table.itemCount, builder: (column) => column);

  GeneratedColumn<bool> get isLocked =>
      $composableBuilder(column: $table.isLocked, builder: (column) => column);

  GeneratedColumn<String> get payloadJson => $composableBuilder(
      column: $table.payloadJson, builder: (column) => column);
}

class $$StoredBillsTableTableManager extends RootTableManager<
    _$AmitasDatabase,
    $StoredBillsTable,
    StoredBill,
    $$StoredBillsTableFilterComposer,
    $$StoredBillsTableOrderingComposer,
    $$StoredBillsTableAnnotationComposer,
    $$StoredBillsTableCreateCompanionBuilder,
    $$StoredBillsTableUpdateCompanionBuilder,
    (
      StoredBill,
      BaseReferences<_$AmitasDatabase, $StoredBillsTable, StoredBill>
    ),
    StoredBill,
    PrefetchHooks Function()> {
  $$StoredBillsTableTableManager(_$AmitasDatabase db, $StoredBillsTable table)
      : super(TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$StoredBillsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$StoredBillsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$StoredBillsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback: ({
            Value<String> id = const Value.absent(),
            Value<String> title = const Value.absent(),
            Value<String> currencyCode = const Value.absent(),
            Value<int> createdAtEpochMs = const Value.absent(),
            Value<int> updatedAtEpochMs = const Value.absent(),
            Value<int> grandTotalCents = const Value.absent(),
            Value<int> participantCount = const Value.absent(),
            Value<int> itemCount = const Value.absent(),
            Value<bool> isLocked = const Value.absent(),
            Value<String> payloadJson = const Value.absent(),
            Value<int> rowid = const Value.absent(),
          }) =>
              StoredBillsCompanion(
            id: id,
            title: title,
            currencyCode: currencyCode,
            createdAtEpochMs: createdAtEpochMs,
            updatedAtEpochMs: updatedAtEpochMs,
            grandTotalCents: grandTotalCents,
            participantCount: participantCount,
            itemCount: itemCount,
            isLocked: isLocked,
            payloadJson: payloadJson,
            rowid: rowid,
          ),
          createCompanionCallback: ({
            required String id,
            required String title,
            required String currencyCode,
            required int createdAtEpochMs,
            required int updatedAtEpochMs,
            required int grandTotalCents,
            required int participantCount,
            required int itemCount,
            Value<bool> isLocked = const Value.absent(),
            required String payloadJson,
            Value<int> rowid = const Value.absent(),
          }) =>
              StoredBillsCompanion.insert(
            id: id,
            title: title,
            currencyCode: currencyCode,
            createdAtEpochMs: createdAtEpochMs,
            updatedAtEpochMs: updatedAtEpochMs,
            grandTotalCents: grandTotalCents,
            participantCount: participantCount,
            itemCount: itemCount,
            isLocked: isLocked,
            payloadJson: payloadJson,
            rowid: rowid,
          ),
          withReferenceMapper: (p0) => p0
              .map((e) => (e.readTable(table), BaseReferences(db, table, e)))
              .toList(),
          prefetchHooksCallback: null,
        ));
}

typedef $$StoredBillsTableProcessedTableManager = ProcessedTableManager<
    _$AmitasDatabase,
    $StoredBillsTable,
    StoredBill,
    $$StoredBillsTableFilterComposer,
    $$StoredBillsTableOrderingComposer,
    $$StoredBillsTableAnnotationComposer,
    $$StoredBillsTableCreateCompanionBuilder,
    $$StoredBillsTableUpdateCompanionBuilder,
    (
      StoredBill,
      BaseReferences<_$AmitasDatabase, $StoredBillsTable, StoredBill>
    ),
    StoredBill,
    PrefetchHooks Function()>;

class $AmitasDatabaseManager {
  final _$AmitasDatabase _db;
  $AmitasDatabaseManager(this._db);
  $$StoredBillsTableTableManager get storedBills =>
      $$StoredBillsTableTableManager(_db, _db.storedBills);
}
