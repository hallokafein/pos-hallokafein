// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'app_database.dart';

// ignore_for_file: type=lint
class $PendingOrderOutboxTable extends PendingOrderOutbox
    with TableInfo<$PendingOrderOutboxTable, PendingOrderOutboxData> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $PendingOrderOutboxTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idempotencyKeyMeta =
      const VerificationMeta('idempotencyKey');
  @override
  late final GeneratedColumn<String> idempotencyKey = GeneratedColumn<String>(
      'idempotency_key', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _payloadJsonMeta =
      const VerificationMeta('payloadJson');
  @override
  late final GeneratedColumn<String> payloadJson = GeneratedColumn<String>(
      'payload_json', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _createdAtMeta =
      const VerificationMeta('createdAt');
  @override
  late final GeneratedColumn<DateTime> createdAt = GeneratedColumn<DateTime>(
      'created_at', aliasedName, false,
      type: DriftSqlType.dateTime, requiredDuringInsert: true);
  static const VerificationMeta _lastAttemptAtMeta =
      const VerificationMeta('lastAttemptAt');
  @override
  late final GeneratedColumn<DateTime> lastAttemptAt =
      GeneratedColumn<DateTime>('last_attempt_at', aliasedName, true,
          type: DriftSqlType.dateTime, requiredDuringInsert: false);
  static const VerificationMeta _attemptCountMeta =
      const VerificationMeta('attemptCount');
  @override
  late final GeneratedColumn<int> attemptCount = GeneratedColumn<int>(
      'attempt_count', aliasedName, false,
      type: DriftSqlType.int,
      requiredDuringInsert: false,
      defaultValue: const Constant(0));
  static const VerificationMeta _fulfillmentStatusMeta =
      const VerificationMeta('fulfillmentStatus');
  @override
  late final GeneratedColumn<String> fulfillmentStatus =
      GeneratedColumn<String>('fulfillment_status', aliasedName, false,
          type: DriftSqlType.string,
          requiredDuringInsert: false,
          defaultValue: const Constant('processing'));
  static const VerificationMeta _syncStatusMeta =
      const VerificationMeta('syncStatus');
  @override
  late final GeneratedColumn<String> syncStatus = GeneratedColumn<String>(
      'sync_status', aliasedName, false,
      type: DriftSqlType.string,
      requiredDuringInsert: false,
      defaultValue: const Constant('pending'));
  static const VerificationMeta _cashAmountReceivedMeta =
      const VerificationMeta('cashAmountReceived');
  @override
  late final GeneratedColumn<int> cashAmountReceived = GeneratedColumn<int>(
      'cash_amount_received', aliasedName, true,
      type: DriftSqlType.int, requiredDuringInsert: false);
  static const VerificationMeta _cashChangeMeta =
      const VerificationMeta('cashChange');
  @override
  late final GeneratedColumn<int> cashChange = GeneratedColumn<int>(
      'cash_change', aliasedName, true,
      type: DriftSqlType.int, requiredDuringInsert: false);
  static const VerificationMeta _hasServerCopyMeta =
      const VerificationMeta('hasServerCopy');
  @override
  late final GeneratedColumn<bool> hasServerCopy = GeneratedColumn<bool>(
      'has_server_copy', aliasedName, false,
      type: DriftSqlType.bool,
      requiredDuringInsert: false,
      defaultConstraints: GeneratedColumn.constraintIsAlways(
          'CHECK ("has_server_copy" IN (0, 1))'),
      defaultValue: const Constant(false));
  static const VerificationMeta _needsFulfillmentSyncMeta =
      const VerificationMeta('needsFulfillmentSync');
  @override
  late final GeneratedColumn<bool> needsFulfillmentSync = GeneratedColumn<bool>(
      'needs_fulfillment_sync', aliasedName, false,
      type: DriftSqlType.bool,
      requiredDuringInsert: false,
      defaultConstraints: GeneratedColumn.constraintIsAlways(
          'CHECK ("needs_fulfillment_sync" IN (0, 1))'),
      defaultValue: const Constant(false));
  @override
  List<GeneratedColumn> get $columns => [
        idempotencyKey,
        payloadJson,
        createdAt,
        lastAttemptAt,
        attemptCount,
        fulfillmentStatus,
        syncStatus,
        cashAmountReceived,
        cashChange,
        hasServerCopy,
        needsFulfillmentSync
      ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'pending_order_outbox';
  @override
  VerificationContext validateIntegrity(
      Insertable<PendingOrderOutboxData> instance,
      {bool isInserting = false}) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('idempotency_key')) {
      context.handle(
          _idempotencyKeyMeta,
          idempotencyKey.isAcceptableOrUnknown(
              data['idempotency_key']!, _idempotencyKeyMeta));
    } else if (isInserting) {
      context.missing(_idempotencyKeyMeta);
    }
    if (data.containsKey('payload_json')) {
      context.handle(
          _payloadJsonMeta,
          payloadJson.isAcceptableOrUnknown(
              data['payload_json']!, _payloadJsonMeta));
    } else if (isInserting) {
      context.missing(_payloadJsonMeta);
    }
    if (data.containsKey('created_at')) {
      context.handle(_createdAtMeta,
          createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta));
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    if (data.containsKey('last_attempt_at')) {
      context.handle(
          _lastAttemptAtMeta,
          lastAttemptAt.isAcceptableOrUnknown(
              data['last_attempt_at']!, _lastAttemptAtMeta));
    }
    if (data.containsKey('attempt_count')) {
      context.handle(
          _attemptCountMeta,
          attemptCount.isAcceptableOrUnknown(
              data['attempt_count']!, _attemptCountMeta));
    }
    if (data.containsKey('fulfillment_status')) {
      context.handle(
          _fulfillmentStatusMeta,
          fulfillmentStatus.isAcceptableOrUnknown(
              data['fulfillment_status']!, _fulfillmentStatusMeta));
    }
    if (data.containsKey('sync_status')) {
      context.handle(
          _syncStatusMeta,
          syncStatus.isAcceptableOrUnknown(
              data['sync_status']!, _syncStatusMeta));
    }
    if (data.containsKey('cash_amount_received')) {
      context.handle(
          _cashAmountReceivedMeta,
          cashAmountReceived.isAcceptableOrUnknown(
              data['cash_amount_received']!, _cashAmountReceivedMeta));
    }
    if (data.containsKey('cash_change')) {
      context.handle(
          _cashChangeMeta,
          cashChange.isAcceptableOrUnknown(
              data['cash_change']!, _cashChangeMeta));
    }
    if (data.containsKey('has_server_copy')) {
      context.handle(
          _hasServerCopyMeta,
          hasServerCopy.isAcceptableOrUnknown(
              data['has_server_copy']!, _hasServerCopyMeta));
    }
    if (data.containsKey('needs_fulfillment_sync')) {
      context.handle(
          _needsFulfillmentSyncMeta,
          needsFulfillmentSync.isAcceptableOrUnknown(
              data['needs_fulfillment_sync']!, _needsFulfillmentSyncMeta));
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {idempotencyKey};
  @override
  PendingOrderOutboxData map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return PendingOrderOutboxData(
      idempotencyKey: attachedDatabase.typeMapping.read(
          DriftSqlType.string, data['${effectivePrefix}idempotency_key'])!,
      payloadJson: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}payload_json'])!,
      createdAt: attachedDatabase.typeMapping
          .read(DriftSqlType.dateTime, data['${effectivePrefix}created_at'])!,
      lastAttemptAt: attachedDatabase.typeMapping.read(
          DriftSqlType.dateTime, data['${effectivePrefix}last_attempt_at']),
      attemptCount: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}attempt_count'])!,
      fulfillmentStatus: attachedDatabase.typeMapping.read(
          DriftSqlType.string, data['${effectivePrefix}fulfillment_status'])!,
      syncStatus: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}sync_status'])!,
      cashAmountReceived: attachedDatabase.typeMapping.read(
          DriftSqlType.int, data['${effectivePrefix}cash_amount_received']),
      cashChange: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}cash_change']),
      hasServerCopy: attachedDatabase.typeMapping
          .read(DriftSqlType.bool, data['${effectivePrefix}has_server_copy'])!,
      needsFulfillmentSync: attachedDatabase.typeMapping.read(
          DriftSqlType.bool, data['${effectivePrefix}needs_fulfillment_sync'])!,
    );
  }

  @override
  $PendingOrderOutboxTable createAlias(String alias) {
    return $PendingOrderOutboxTable(attachedDatabase, alias);
  }
}

class PendingOrderOutboxData extends DataClass
    implements Insertable<PendingOrderOutboxData> {
  final String idempotencyKey;
  final String payloadJson;
  final DateTime createdAt;
  final DateTime? lastAttemptAt;
  final int attemptCount;
  final String fulfillmentStatus;
  final String syncStatus;
  final int? cashAmountReceived;
  final int? cashChange;
  final bool hasServerCopy;
  final bool needsFulfillmentSync;
  const PendingOrderOutboxData(
      {required this.idempotencyKey,
      required this.payloadJson,
      required this.createdAt,
      this.lastAttemptAt,
      required this.attemptCount,
      required this.fulfillmentStatus,
      required this.syncStatus,
      this.cashAmountReceived,
      this.cashChange,
      required this.hasServerCopy,
      required this.needsFulfillmentSync});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['idempotency_key'] = Variable<String>(idempotencyKey);
    map['payload_json'] = Variable<String>(payloadJson);
    map['created_at'] = Variable<DateTime>(createdAt);
    if (!nullToAbsent || lastAttemptAt != null) {
      map['last_attempt_at'] = Variable<DateTime>(lastAttemptAt);
    }
    map['attempt_count'] = Variable<int>(attemptCount);
    map['fulfillment_status'] = Variable<String>(fulfillmentStatus);
    map['sync_status'] = Variable<String>(syncStatus);
    if (!nullToAbsent || cashAmountReceived != null) {
      map['cash_amount_received'] = Variable<int>(cashAmountReceived);
    }
    if (!nullToAbsent || cashChange != null) {
      map['cash_change'] = Variable<int>(cashChange);
    }
    map['has_server_copy'] = Variable<bool>(hasServerCopy);
    map['needs_fulfillment_sync'] = Variable<bool>(needsFulfillmentSync);
    return map;
  }

  PendingOrderOutboxCompanion toCompanion(bool nullToAbsent) {
    return PendingOrderOutboxCompanion(
      idempotencyKey: Value(idempotencyKey),
      payloadJson: Value(payloadJson),
      createdAt: Value(createdAt),
      lastAttemptAt: lastAttemptAt == null && nullToAbsent
          ? const Value.absent()
          : Value(lastAttemptAt),
      attemptCount: Value(attemptCount),
      fulfillmentStatus: Value(fulfillmentStatus),
      syncStatus: Value(syncStatus),
      cashAmountReceived: cashAmountReceived == null && nullToAbsent
          ? const Value.absent()
          : Value(cashAmountReceived),
      cashChange: cashChange == null && nullToAbsent
          ? const Value.absent()
          : Value(cashChange),
      hasServerCopy: Value(hasServerCopy),
      needsFulfillmentSync: Value(needsFulfillmentSync),
    );
  }

  factory PendingOrderOutboxData.fromJson(Map<String, dynamic> json,
      {ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return PendingOrderOutboxData(
      idempotencyKey: serializer.fromJson<String>(json['idempotencyKey']),
      payloadJson: serializer.fromJson<String>(json['payloadJson']),
      createdAt: serializer.fromJson<DateTime>(json['createdAt']),
      lastAttemptAt: serializer.fromJson<DateTime?>(json['lastAttemptAt']),
      attemptCount: serializer.fromJson<int>(json['attemptCount']),
      fulfillmentStatus: serializer.fromJson<String>(json['fulfillmentStatus']),
      syncStatus: serializer.fromJson<String>(json['syncStatus']),
      cashAmountReceived: serializer.fromJson<int?>(json['cashAmountReceived']),
      cashChange: serializer.fromJson<int?>(json['cashChange']),
      hasServerCopy: serializer.fromJson<bool>(json['hasServerCopy']),
      needsFulfillmentSync:
          serializer.fromJson<bool>(json['needsFulfillmentSync']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'idempotencyKey': serializer.toJson<String>(idempotencyKey),
      'payloadJson': serializer.toJson<String>(payloadJson),
      'createdAt': serializer.toJson<DateTime>(createdAt),
      'lastAttemptAt': serializer.toJson<DateTime?>(lastAttemptAt),
      'attemptCount': serializer.toJson<int>(attemptCount),
      'fulfillmentStatus': serializer.toJson<String>(fulfillmentStatus),
      'syncStatus': serializer.toJson<String>(syncStatus),
      'cashAmountReceived': serializer.toJson<int?>(cashAmountReceived),
      'cashChange': serializer.toJson<int?>(cashChange),
      'hasServerCopy': serializer.toJson<bool>(hasServerCopy),
      'needsFulfillmentSync': serializer.toJson<bool>(needsFulfillmentSync),
    };
  }

  PendingOrderOutboxData copyWith(
          {String? idempotencyKey,
          String? payloadJson,
          DateTime? createdAt,
          Value<DateTime?> lastAttemptAt = const Value.absent(),
          int? attemptCount,
          String? fulfillmentStatus,
          String? syncStatus,
          Value<int?> cashAmountReceived = const Value.absent(),
          Value<int?> cashChange = const Value.absent(),
          bool? hasServerCopy,
          bool? needsFulfillmentSync}) =>
      PendingOrderOutboxData(
        idempotencyKey: idempotencyKey ?? this.idempotencyKey,
        payloadJson: payloadJson ?? this.payloadJson,
        createdAt: createdAt ?? this.createdAt,
        lastAttemptAt:
            lastAttemptAt.present ? lastAttemptAt.value : this.lastAttemptAt,
        attemptCount: attemptCount ?? this.attemptCount,
        fulfillmentStatus: fulfillmentStatus ?? this.fulfillmentStatus,
        syncStatus: syncStatus ?? this.syncStatus,
        cashAmountReceived: cashAmountReceived.present
            ? cashAmountReceived.value
            : this.cashAmountReceived,
        cashChange: cashChange.present ? cashChange.value : this.cashChange,
        hasServerCopy: hasServerCopy ?? this.hasServerCopy,
        needsFulfillmentSync: needsFulfillmentSync ?? this.needsFulfillmentSync,
      );
  PendingOrderOutboxData copyWithCompanion(PendingOrderOutboxCompanion data) {
    return PendingOrderOutboxData(
      idempotencyKey: data.idempotencyKey.present
          ? data.idempotencyKey.value
          : this.idempotencyKey,
      payloadJson:
          data.payloadJson.present ? data.payloadJson.value : this.payloadJson,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
      lastAttemptAt: data.lastAttemptAt.present
          ? data.lastAttemptAt.value
          : this.lastAttemptAt,
      attemptCount: data.attemptCount.present
          ? data.attemptCount.value
          : this.attemptCount,
      fulfillmentStatus: data.fulfillmentStatus.present
          ? data.fulfillmentStatus.value
          : this.fulfillmentStatus,
      syncStatus:
          data.syncStatus.present ? data.syncStatus.value : this.syncStatus,
      cashAmountReceived: data.cashAmountReceived.present
          ? data.cashAmountReceived.value
          : this.cashAmountReceived,
      cashChange:
          data.cashChange.present ? data.cashChange.value : this.cashChange,
      hasServerCopy: data.hasServerCopy.present
          ? data.hasServerCopy.value
          : this.hasServerCopy,
      needsFulfillmentSync: data.needsFulfillmentSync.present
          ? data.needsFulfillmentSync.value
          : this.needsFulfillmentSync,
    );
  }

  @override
  String toString() {
    return (StringBuffer('PendingOrderOutboxData(')
          ..write('idempotencyKey: $idempotencyKey, ')
          ..write('payloadJson: $payloadJson, ')
          ..write('createdAt: $createdAt, ')
          ..write('lastAttemptAt: $lastAttemptAt, ')
          ..write('attemptCount: $attemptCount, ')
          ..write('fulfillmentStatus: $fulfillmentStatus, ')
          ..write('syncStatus: $syncStatus, ')
          ..write('cashAmountReceived: $cashAmountReceived, ')
          ..write('cashChange: $cashChange, ')
          ..write('hasServerCopy: $hasServerCopy, ')
          ..write('needsFulfillmentSync: $needsFulfillmentSync')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
      idempotencyKey,
      payloadJson,
      createdAt,
      lastAttemptAt,
      attemptCount,
      fulfillmentStatus,
      syncStatus,
      cashAmountReceived,
      cashChange,
      hasServerCopy,
      needsFulfillmentSync);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is PendingOrderOutboxData &&
          other.idempotencyKey == this.idempotencyKey &&
          other.payloadJson == this.payloadJson &&
          other.createdAt == this.createdAt &&
          other.lastAttemptAt == this.lastAttemptAt &&
          other.attemptCount == this.attemptCount &&
          other.fulfillmentStatus == this.fulfillmentStatus &&
          other.syncStatus == this.syncStatus &&
          other.cashAmountReceived == this.cashAmountReceived &&
          other.cashChange == this.cashChange &&
          other.hasServerCopy == this.hasServerCopy &&
          other.needsFulfillmentSync == this.needsFulfillmentSync);
}

class PendingOrderOutboxCompanion
    extends UpdateCompanion<PendingOrderOutboxData> {
  final Value<String> idempotencyKey;
  final Value<String> payloadJson;
  final Value<DateTime> createdAt;
  final Value<DateTime?> lastAttemptAt;
  final Value<int> attemptCount;
  final Value<String> fulfillmentStatus;
  final Value<String> syncStatus;
  final Value<int?> cashAmountReceived;
  final Value<int?> cashChange;
  final Value<bool> hasServerCopy;
  final Value<bool> needsFulfillmentSync;
  final Value<int> rowid;
  const PendingOrderOutboxCompanion({
    this.idempotencyKey = const Value.absent(),
    this.payloadJson = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.lastAttemptAt = const Value.absent(),
    this.attemptCount = const Value.absent(),
    this.fulfillmentStatus = const Value.absent(),
    this.syncStatus = const Value.absent(),
    this.cashAmountReceived = const Value.absent(),
    this.cashChange = const Value.absent(),
    this.hasServerCopy = const Value.absent(),
    this.needsFulfillmentSync = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  PendingOrderOutboxCompanion.insert({
    required String idempotencyKey,
    required String payloadJson,
    required DateTime createdAt,
    this.lastAttemptAt = const Value.absent(),
    this.attemptCount = const Value.absent(),
    this.fulfillmentStatus = const Value.absent(),
    this.syncStatus = const Value.absent(),
    this.cashAmountReceived = const Value.absent(),
    this.cashChange = const Value.absent(),
    this.hasServerCopy = const Value.absent(),
    this.needsFulfillmentSync = const Value.absent(),
    this.rowid = const Value.absent(),
  })  : idempotencyKey = Value(idempotencyKey),
        payloadJson = Value(payloadJson),
        createdAt = Value(createdAt);
  static Insertable<PendingOrderOutboxData> custom({
    Expression<String>? idempotencyKey,
    Expression<String>? payloadJson,
    Expression<DateTime>? createdAt,
    Expression<DateTime>? lastAttemptAt,
    Expression<int>? attemptCount,
    Expression<String>? fulfillmentStatus,
    Expression<String>? syncStatus,
    Expression<int>? cashAmountReceived,
    Expression<int>? cashChange,
    Expression<bool>? hasServerCopy,
    Expression<bool>? needsFulfillmentSync,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (idempotencyKey != null) 'idempotency_key': idempotencyKey,
      if (payloadJson != null) 'payload_json': payloadJson,
      if (createdAt != null) 'created_at': createdAt,
      if (lastAttemptAt != null) 'last_attempt_at': lastAttemptAt,
      if (attemptCount != null) 'attempt_count': attemptCount,
      if (fulfillmentStatus != null) 'fulfillment_status': fulfillmentStatus,
      if (syncStatus != null) 'sync_status': syncStatus,
      if (cashAmountReceived != null)
        'cash_amount_received': cashAmountReceived,
      if (cashChange != null) 'cash_change': cashChange,
      if (hasServerCopy != null) 'has_server_copy': hasServerCopy,
      if (needsFulfillmentSync != null)
        'needs_fulfillment_sync': needsFulfillmentSync,
      if (rowid != null) 'rowid': rowid,
    });
  }

  PendingOrderOutboxCompanion copyWith(
      {Value<String>? idempotencyKey,
      Value<String>? payloadJson,
      Value<DateTime>? createdAt,
      Value<DateTime?>? lastAttemptAt,
      Value<int>? attemptCount,
      Value<String>? fulfillmentStatus,
      Value<String>? syncStatus,
      Value<int?>? cashAmountReceived,
      Value<int?>? cashChange,
      Value<bool>? hasServerCopy,
      Value<bool>? needsFulfillmentSync,
      Value<int>? rowid}) {
    return PendingOrderOutboxCompanion(
      idempotencyKey: idempotencyKey ?? this.idempotencyKey,
      payloadJson: payloadJson ?? this.payloadJson,
      createdAt: createdAt ?? this.createdAt,
      lastAttemptAt: lastAttemptAt ?? this.lastAttemptAt,
      attemptCount: attemptCount ?? this.attemptCount,
      fulfillmentStatus: fulfillmentStatus ?? this.fulfillmentStatus,
      syncStatus: syncStatus ?? this.syncStatus,
      cashAmountReceived: cashAmountReceived ?? this.cashAmountReceived,
      cashChange: cashChange ?? this.cashChange,
      hasServerCopy: hasServerCopy ?? this.hasServerCopy,
      needsFulfillmentSync: needsFulfillmentSync ?? this.needsFulfillmentSync,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (idempotencyKey.present) {
      map['idempotency_key'] = Variable<String>(idempotencyKey.value);
    }
    if (payloadJson.present) {
      map['payload_json'] = Variable<String>(payloadJson.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<DateTime>(createdAt.value);
    }
    if (lastAttemptAt.present) {
      map['last_attempt_at'] = Variable<DateTime>(lastAttemptAt.value);
    }
    if (attemptCount.present) {
      map['attempt_count'] = Variable<int>(attemptCount.value);
    }
    if (fulfillmentStatus.present) {
      map['fulfillment_status'] = Variable<String>(fulfillmentStatus.value);
    }
    if (syncStatus.present) {
      map['sync_status'] = Variable<String>(syncStatus.value);
    }
    if (cashAmountReceived.present) {
      map['cash_amount_received'] = Variable<int>(cashAmountReceived.value);
    }
    if (cashChange.present) {
      map['cash_change'] = Variable<int>(cashChange.value);
    }
    if (hasServerCopy.present) {
      map['has_server_copy'] = Variable<bool>(hasServerCopy.value);
    }
    if (needsFulfillmentSync.present) {
      map['needs_fulfillment_sync'] =
          Variable<bool>(needsFulfillmentSync.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('PendingOrderOutboxCompanion(')
          ..write('idempotencyKey: $idempotencyKey, ')
          ..write('payloadJson: $payloadJson, ')
          ..write('createdAt: $createdAt, ')
          ..write('lastAttemptAt: $lastAttemptAt, ')
          ..write('attemptCount: $attemptCount, ')
          ..write('fulfillmentStatus: $fulfillmentStatus, ')
          ..write('syncStatus: $syncStatus, ')
          ..write('cashAmountReceived: $cashAmountReceived, ')
          ..write('cashChange: $cashChange, ')
          ..write('hasServerCopy: $hasServerCopy, ')
          ..write('needsFulfillmentSync: $needsFulfillmentSync, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $ServerMenuCacheTable extends ServerMenuCache
    with TableInfo<$ServerMenuCacheTable, ServerMenuCacheData> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $ServerMenuCacheTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _codeMeta = const VerificationMeta('code');
  @override
  late final GeneratedColumn<String> code = GeneratedColumn<String>(
      'code', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _payloadJsonMeta =
      const VerificationMeta('payloadJson');
  @override
  late final GeneratedColumn<String> payloadJson = GeneratedColumn<String>(
      'payload_json', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  @override
  List<GeneratedColumn> get $columns => [code, payloadJson];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'server_menu_cache';
  @override
  VerificationContext validateIntegrity(
      Insertable<ServerMenuCacheData> instance,
      {bool isInserting = false}) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('code')) {
      context.handle(
          _codeMeta, code.isAcceptableOrUnknown(data['code']!, _codeMeta));
    } else if (isInserting) {
      context.missing(_codeMeta);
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
  Set<GeneratedColumn> get $primaryKey => {code};
  @override
  ServerMenuCacheData map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return ServerMenuCacheData(
      code: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}code'])!,
      payloadJson: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}payload_json'])!,
    );
  }

  @override
  $ServerMenuCacheTable createAlias(String alias) {
    return $ServerMenuCacheTable(attachedDatabase, alias);
  }
}

class ServerMenuCacheData extends DataClass
    implements Insertable<ServerMenuCacheData> {
  final String code;
  final String payloadJson;
  const ServerMenuCacheData({required this.code, required this.payloadJson});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['code'] = Variable<String>(code);
    map['payload_json'] = Variable<String>(payloadJson);
    return map;
  }

  ServerMenuCacheCompanion toCompanion(bool nullToAbsent) {
    return ServerMenuCacheCompanion(
      code: Value(code),
      payloadJson: Value(payloadJson),
    );
  }

  factory ServerMenuCacheData.fromJson(Map<String, dynamic> json,
      {ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return ServerMenuCacheData(
      code: serializer.fromJson<String>(json['code']),
      payloadJson: serializer.fromJson<String>(json['payloadJson']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'code': serializer.toJson<String>(code),
      'payloadJson': serializer.toJson<String>(payloadJson),
    };
  }

  ServerMenuCacheData copyWith({String? code, String? payloadJson}) =>
      ServerMenuCacheData(
        code: code ?? this.code,
        payloadJson: payloadJson ?? this.payloadJson,
      );
  ServerMenuCacheData copyWithCompanion(ServerMenuCacheCompanion data) {
    return ServerMenuCacheData(
      code: data.code.present ? data.code.value : this.code,
      payloadJson:
          data.payloadJson.present ? data.payloadJson.value : this.payloadJson,
    );
  }

  @override
  String toString() {
    return (StringBuffer('ServerMenuCacheData(')
          ..write('code: $code, ')
          ..write('payloadJson: $payloadJson')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(code, payloadJson);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ServerMenuCacheData &&
          other.code == this.code &&
          other.payloadJson == this.payloadJson);
}

class ServerMenuCacheCompanion extends UpdateCompanion<ServerMenuCacheData> {
  final Value<String> code;
  final Value<String> payloadJson;
  final Value<int> rowid;
  const ServerMenuCacheCompanion({
    this.code = const Value.absent(),
    this.payloadJson = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  ServerMenuCacheCompanion.insert({
    required String code,
    required String payloadJson,
    this.rowid = const Value.absent(),
  })  : code = Value(code),
        payloadJson = Value(payloadJson);
  static Insertable<ServerMenuCacheData> custom({
    Expression<String>? code,
    Expression<String>? payloadJson,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (code != null) 'code': code,
      if (payloadJson != null) 'payload_json': payloadJson,
      if (rowid != null) 'rowid': rowid,
    });
  }

  ServerMenuCacheCompanion copyWith(
      {Value<String>? code, Value<String>? payloadJson, Value<int>? rowid}) {
    return ServerMenuCacheCompanion(
      code: code ?? this.code,
      payloadJson: payloadJson ?? this.payloadJson,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (code.present) {
      map['code'] = Variable<String>(code.value);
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
    return (StringBuffer('ServerMenuCacheCompanion(')
          ..write('code: $code, ')
          ..write('payloadJson: $payloadJson, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $MenuPricingEntriesTable extends MenuPricingEntries
    with TableInfo<$MenuPricingEntriesTable, MenuPricingEntry> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $MenuPricingEntriesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _productIdMeta =
      const VerificationMeta('productId');
  @override
  late final GeneratedColumn<String> productId = GeneratedColumn<String>(
      'product_id', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _hppMeta = const VerificationMeta('hpp');
  @override
  late final GeneratedColumn<int> hpp = GeneratedColumn<int>(
      'hpp', aliasedName, false,
      type: DriftSqlType.int, requiredDuringInsert: true);
  static const VerificationMeta _targetMarginPercentMeta =
      const VerificationMeta('targetMarginPercent');
  @override
  late final GeneratedColumn<int> targetMarginPercent = GeneratedColumn<int>(
      'target_margin_percent', aliasedName, false,
      type: DriftSqlType.int,
      requiredDuringInsert: false,
      defaultValue: const Constant(60));
  static const VerificationMeta _salePriceMeta =
      const VerificationMeta('salePrice');
  @override
  late final GeneratedColumn<int> salePrice = GeneratedColumn<int>(
      'sale_price', aliasedName, false,
      type: DriftSqlType.int, requiredDuringInsert: true);
  @override
  List<GeneratedColumn> get $columns =>
      [productId, hpp, targetMarginPercent, salePrice];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'menu_pricing_entries';
  @override
  VerificationContext validateIntegrity(Insertable<MenuPricingEntry> instance,
      {bool isInserting = false}) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('product_id')) {
      context.handle(_productIdMeta,
          productId.isAcceptableOrUnknown(data['product_id']!, _productIdMeta));
    } else if (isInserting) {
      context.missing(_productIdMeta);
    }
    if (data.containsKey('hpp')) {
      context.handle(
          _hppMeta, hpp.isAcceptableOrUnknown(data['hpp']!, _hppMeta));
    } else if (isInserting) {
      context.missing(_hppMeta);
    }
    if (data.containsKey('target_margin_percent')) {
      context.handle(
          _targetMarginPercentMeta,
          targetMarginPercent.isAcceptableOrUnknown(
              data['target_margin_percent']!, _targetMarginPercentMeta));
    }
    if (data.containsKey('sale_price')) {
      context.handle(_salePriceMeta,
          salePrice.isAcceptableOrUnknown(data['sale_price']!, _salePriceMeta));
    } else if (isInserting) {
      context.missing(_salePriceMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {productId};
  @override
  MenuPricingEntry map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return MenuPricingEntry(
      productId: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}product_id'])!,
      hpp: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}hpp'])!,
      targetMarginPercent: attachedDatabase.typeMapping.read(
          DriftSqlType.int, data['${effectivePrefix}target_margin_percent'])!,
      salePrice: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}sale_price'])!,
    );
  }

  @override
  $MenuPricingEntriesTable createAlias(String alias) {
    return $MenuPricingEntriesTable(attachedDatabase, alias);
  }
}

class MenuPricingEntry extends DataClass
    implements Insertable<MenuPricingEntry> {
  final String productId;
  final int hpp;
  final int targetMarginPercent;
  final int salePrice;
  const MenuPricingEntry(
      {required this.productId,
      required this.hpp,
      required this.targetMarginPercent,
      required this.salePrice});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['product_id'] = Variable<String>(productId);
    map['hpp'] = Variable<int>(hpp);
    map['target_margin_percent'] = Variable<int>(targetMarginPercent);
    map['sale_price'] = Variable<int>(salePrice);
    return map;
  }

  MenuPricingEntriesCompanion toCompanion(bool nullToAbsent) {
    return MenuPricingEntriesCompanion(
      productId: Value(productId),
      hpp: Value(hpp),
      targetMarginPercent: Value(targetMarginPercent),
      salePrice: Value(salePrice),
    );
  }

  factory MenuPricingEntry.fromJson(Map<String, dynamic> json,
      {ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return MenuPricingEntry(
      productId: serializer.fromJson<String>(json['productId']),
      hpp: serializer.fromJson<int>(json['hpp']),
      targetMarginPercent:
          serializer.fromJson<int>(json['targetMarginPercent']),
      salePrice: serializer.fromJson<int>(json['salePrice']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'productId': serializer.toJson<String>(productId),
      'hpp': serializer.toJson<int>(hpp),
      'targetMarginPercent': serializer.toJson<int>(targetMarginPercent),
      'salePrice': serializer.toJson<int>(salePrice),
    };
  }

  MenuPricingEntry copyWith(
          {String? productId,
          int? hpp,
          int? targetMarginPercent,
          int? salePrice}) =>
      MenuPricingEntry(
        productId: productId ?? this.productId,
        hpp: hpp ?? this.hpp,
        targetMarginPercent: targetMarginPercent ?? this.targetMarginPercent,
        salePrice: salePrice ?? this.salePrice,
      );
  MenuPricingEntry copyWithCompanion(MenuPricingEntriesCompanion data) {
    return MenuPricingEntry(
      productId: data.productId.present ? data.productId.value : this.productId,
      hpp: data.hpp.present ? data.hpp.value : this.hpp,
      targetMarginPercent: data.targetMarginPercent.present
          ? data.targetMarginPercent.value
          : this.targetMarginPercent,
      salePrice: data.salePrice.present ? data.salePrice.value : this.salePrice,
    );
  }

  @override
  String toString() {
    return (StringBuffer('MenuPricingEntry(')
          ..write('productId: $productId, ')
          ..write('hpp: $hpp, ')
          ..write('targetMarginPercent: $targetMarginPercent, ')
          ..write('salePrice: $salePrice')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode =>
      Object.hash(productId, hpp, targetMarginPercent, salePrice);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is MenuPricingEntry &&
          other.productId == this.productId &&
          other.hpp == this.hpp &&
          other.targetMarginPercent == this.targetMarginPercent &&
          other.salePrice == this.salePrice);
}

class MenuPricingEntriesCompanion extends UpdateCompanion<MenuPricingEntry> {
  final Value<String> productId;
  final Value<int> hpp;
  final Value<int> targetMarginPercent;
  final Value<int> salePrice;
  final Value<int> rowid;
  const MenuPricingEntriesCompanion({
    this.productId = const Value.absent(),
    this.hpp = const Value.absent(),
    this.targetMarginPercent = const Value.absent(),
    this.salePrice = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  MenuPricingEntriesCompanion.insert({
    required String productId,
    required int hpp,
    this.targetMarginPercent = const Value.absent(),
    required int salePrice,
    this.rowid = const Value.absent(),
  })  : productId = Value(productId),
        hpp = Value(hpp),
        salePrice = Value(salePrice);
  static Insertable<MenuPricingEntry> custom({
    Expression<String>? productId,
    Expression<int>? hpp,
    Expression<int>? targetMarginPercent,
    Expression<int>? salePrice,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (productId != null) 'product_id': productId,
      if (hpp != null) 'hpp': hpp,
      if (targetMarginPercent != null)
        'target_margin_percent': targetMarginPercent,
      if (salePrice != null) 'sale_price': salePrice,
      if (rowid != null) 'rowid': rowid,
    });
  }

  MenuPricingEntriesCompanion copyWith(
      {Value<String>? productId,
      Value<int>? hpp,
      Value<int>? targetMarginPercent,
      Value<int>? salePrice,
      Value<int>? rowid}) {
    return MenuPricingEntriesCompanion(
      productId: productId ?? this.productId,
      hpp: hpp ?? this.hpp,
      targetMarginPercent: targetMarginPercent ?? this.targetMarginPercent,
      salePrice: salePrice ?? this.salePrice,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (productId.present) {
      map['product_id'] = Variable<String>(productId.value);
    }
    if (hpp.present) {
      map['hpp'] = Variable<int>(hpp.value);
    }
    if (targetMarginPercent.present) {
      map['target_margin_percent'] = Variable<int>(targetMarginPercent.value);
    }
    if (salePrice.present) {
      map['sale_price'] = Variable<int>(salePrice.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('MenuPricingEntriesCompanion(')
          ..write('productId: $productId, ')
          ..write('hpp: $hpp, ')
          ..write('targetMarginPercent: $targetMarginPercent, ')
          ..write('salePrice: $salePrice, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $OwnerIngredientEntriesTable extends OwnerIngredientEntries
    with TableInfo<$OwnerIngredientEntriesTable, OwnerIngredientEntry> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $OwnerIngredientEntriesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
      'id', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _nameMeta = const VerificationMeta('name');
  @override
  late final GeneratedColumn<String> name = GeneratedColumn<String>(
      'name', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _packageQuantityMeta =
      const VerificationMeta('packageQuantity');
  @override
  late final GeneratedColumn<double> packageQuantity = GeneratedColumn<double>(
      'package_quantity', aliasedName, false,
      type: DriftSqlType.double, requiredDuringInsert: true);
  static const VerificationMeta _packagePriceMeta =
      const VerificationMeta('packagePrice');
  @override
  late final GeneratedColumn<int> packagePrice = GeneratedColumn<int>(
      'package_price', aliasedName, false,
      type: DriftSqlType.int, requiredDuringInsert: true);
  static const VerificationMeta _unitMeta = const VerificationMeta('unit');
  @override
  late final GeneratedColumn<String> unit = GeneratedColumn<String>(
      'unit', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  @override
  List<GeneratedColumn> get $columns =>
      [id, name, packageQuantity, packagePrice, unit];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'owner_ingredient_entries';
  @override
  VerificationContext validateIntegrity(
      Insertable<OwnerIngredientEntry> instance,
      {bool isInserting = false}) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('name')) {
      context.handle(
          _nameMeta, name.isAcceptableOrUnknown(data['name']!, _nameMeta));
    } else if (isInserting) {
      context.missing(_nameMeta);
    }
    if (data.containsKey('package_quantity')) {
      context.handle(
          _packageQuantityMeta,
          packageQuantity.isAcceptableOrUnknown(
              data['package_quantity']!, _packageQuantityMeta));
    } else if (isInserting) {
      context.missing(_packageQuantityMeta);
    }
    if (data.containsKey('package_price')) {
      context.handle(
          _packagePriceMeta,
          packagePrice.isAcceptableOrUnknown(
              data['package_price']!, _packagePriceMeta));
    } else if (isInserting) {
      context.missing(_packagePriceMeta);
    }
    if (data.containsKey('unit')) {
      context.handle(
          _unitMeta, unit.isAcceptableOrUnknown(data['unit']!, _unitMeta));
    } else if (isInserting) {
      context.missing(_unitMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  OwnerIngredientEntry map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return OwnerIngredientEntry(
      id: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}id'])!,
      name: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}name'])!,
      packageQuantity: attachedDatabase.typeMapping.read(
          DriftSqlType.double, data['${effectivePrefix}package_quantity'])!,
      packagePrice: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}package_price'])!,
      unit: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}unit'])!,
    );
  }

  @override
  $OwnerIngredientEntriesTable createAlias(String alias) {
    return $OwnerIngredientEntriesTable(attachedDatabase, alias);
  }
}

class OwnerIngredientEntry extends DataClass
    implements Insertable<OwnerIngredientEntry> {
  final String id;
  final String name;
  final double packageQuantity;
  final int packagePrice;
  final String unit;
  const OwnerIngredientEntry(
      {required this.id,
      required this.name,
      required this.packageQuantity,
      required this.packagePrice,
      required this.unit});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['name'] = Variable<String>(name);
    map['package_quantity'] = Variable<double>(packageQuantity);
    map['package_price'] = Variable<int>(packagePrice);
    map['unit'] = Variable<String>(unit);
    return map;
  }

  OwnerIngredientEntriesCompanion toCompanion(bool nullToAbsent) {
    return OwnerIngredientEntriesCompanion(
      id: Value(id),
      name: Value(name),
      packageQuantity: Value(packageQuantity),
      packagePrice: Value(packagePrice),
      unit: Value(unit),
    );
  }

  factory OwnerIngredientEntry.fromJson(Map<String, dynamic> json,
      {ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return OwnerIngredientEntry(
      id: serializer.fromJson<String>(json['id']),
      name: serializer.fromJson<String>(json['name']),
      packageQuantity: serializer.fromJson<double>(json['packageQuantity']),
      packagePrice: serializer.fromJson<int>(json['packagePrice']),
      unit: serializer.fromJson<String>(json['unit']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'name': serializer.toJson<String>(name),
      'packageQuantity': serializer.toJson<double>(packageQuantity),
      'packagePrice': serializer.toJson<int>(packagePrice),
      'unit': serializer.toJson<String>(unit),
    };
  }

  OwnerIngredientEntry copyWith(
          {String? id,
          String? name,
          double? packageQuantity,
          int? packagePrice,
          String? unit}) =>
      OwnerIngredientEntry(
        id: id ?? this.id,
        name: name ?? this.name,
        packageQuantity: packageQuantity ?? this.packageQuantity,
        packagePrice: packagePrice ?? this.packagePrice,
        unit: unit ?? this.unit,
      );
  OwnerIngredientEntry copyWithCompanion(OwnerIngredientEntriesCompanion data) {
    return OwnerIngredientEntry(
      id: data.id.present ? data.id.value : this.id,
      name: data.name.present ? data.name.value : this.name,
      packageQuantity: data.packageQuantity.present
          ? data.packageQuantity.value
          : this.packageQuantity,
      packagePrice: data.packagePrice.present
          ? data.packagePrice.value
          : this.packagePrice,
      unit: data.unit.present ? data.unit.value : this.unit,
    );
  }

  @override
  String toString() {
    return (StringBuffer('OwnerIngredientEntry(')
          ..write('id: $id, ')
          ..write('name: $name, ')
          ..write('packageQuantity: $packageQuantity, ')
          ..write('packagePrice: $packagePrice, ')
          ..write('unit: $unit')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode =>
      Object.hash(id, name, packageQuantity, packagePrice, unit);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is OwnerIngredientEntry &&
          other.id == this.id &&
          other.name == this.name &&
          other.packageQuantity == this.packageQuantity &&
          other.packagePrice == this.packagePrice &&
          other.unit == this.unit);
}

class OwnerIngredientEntriesCompanion
    extends UpdateCompanion<OwnerIngredientEntry> {
  final Value<String> id;
  final Value<String> name;
  final Value<double> packageQuantity;
  final Value<int> packagePrice;
  final Value<String> unit;
  final Value<int> rowid;
  const OwnerIngredientEntriesCompanion({
    this.id = const Value.absent(),
    this.name = const Value.absent(),
    this.packageQuantity = const Value.absent(),
    this.packagePrice = const Value.absent(),
    this.unit = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  OwnerIngredientEntriesCompanion.insert({
    required String id,
    required String name,
    required double packageQuantity,
    required int packagePrice,
    required String unit,
    this.rowid = const Value.absent(),
  })  : id = Value(id),
        name = Value(name),
        packageQuantity = Value(packageQuantity),
        packagePrice = Value(packagePrice),
        unit = Value(unit);
  static Insertable<OwnerIngredientEntry> custom({
    Expression<String>? id,
    Expression<String>? name,
    Expression<double>? packageQuantity,
    Expression<int>? packagePrice,
    Expression<String>? unit,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (name != null) 'name': name,
      if (packageQuantity != null) 'package_quantity': packageQuantity,
      if (packagePrice != null) 'package_price': packagePrice,
      if (unit != null) 'unit': unit,
      if (rowid != null) 'rowid': rowid,
    });
  }

  OwnerIngredientEntriesCompanion copyWith(
      {Value<String>? id,
      Value<String>? name,
      Value<double>? packageQuantity,
      Value<int>? packagePrice,
      Value<String>? unit,
      Value<int>? rowid}) {
    return OwnerIngredientEntriesCompanion(
      id: id ?? this.id,
      name: name ?? this.name,
      packageQuantity: packageQuantity ?? this.packageQuantity,
      packagePrice: packagePrice ?? this.packagePrice,
      unit: unit ?? this.unit,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (name.present) {
      map['name'] = Variable<String>(name.value);
    }
    if (packageQuantity.present) {
      map['package_quantity'] = Variable<double>(packageQuantity.value);
    }
    if (packagePrice.present) {
      map['package_price'] = Variable<int>(packagePrice.value);
    }
    if (unit.present) {
      map['unit'] = Variable<String>(unit.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('OwnerIngredientEntriesCompanion(')
          ..write('id: $id, ')
          ..write('name: $name, ')
          ..write('packageQuantity: $packageQuantity, ')
          ..write('packagePrice: $packagePrice, ')
          ..write('unit: $unit, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $OwnerRecipeLinesTable extends OwnerRecipeLines
    with TableInfo<$OwnerRecipeLinesTable, OwnerRecipeLine> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $OwnerRecipeLinesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _productIdMeta =
      const VerificationMeta('productId');
  @override
  late final GeneratedColumn<String> productId = GeneratedColumn<String>(
      'product_id', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _ingredientIdMeta =
      const VerificationMeta('ingredientId');
  @override
  late final GeneratedColumn<String> ingredientId = GeneratedColumn<String>(
      'ingredient_id', aliasedName, false,
      type: DriftSqlType.string,
      requiredDuringInsert: true,
      defaultConstraints: GeneratedColumn.constraintIsAlways(
          'REFERENCES owner_ingredient_entries (id)'));
  static const VerificationMeta _quantityMeta =
      const VerificationMeta('quantity');
  @override
  late final GeneratedColumn<double> quantity = GeneratedColumn<double>(
      'quantity', aliasedName, false,
      type: DriftSqlType.double, requiredDuringInsert: true);
  @override
  List<GeneratedColumn> get $columns => [productId, ingredientId, quantity];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'owner_recipe_lines';
  @override
  VerificationContext validateIntegrity(Insertable<OwnerRecipeLine> instance,
      {bool isInserting = false}) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('product_id')) {
      context.handle(_productIdMeta,
          productId.isAcceptableOrUnknown(data['product_id']!, _productIdMeta));
    } else if (isInserting) {
      context.missing(_productIdMeta);
    }
    if (data.containsKey('ingredient_id')) {
      context.handle(
          _ingredientIdMeta,
          ingredientId.isAcceptableOrUnknown(
              data['ingredient_id']!, _ingredientIdMeta));
    } else if (isInserting) {
      context.missing(_ingredientIdMeta);
    }
    if (data.containsKey('quantity')) {
      context.handle(_quantityMeta,
          quantity.isAcceptableOrUnknown(data['quantity']!, _quantityMeta));
    } else if (isInserting) {
      context.missing(_quantityMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {productId, ingredientId};
  @override
  OwnerRecipeLine map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return OwnerRecipeLine(
      productId: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}product_id'])!,
      ingredientId: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}ingredient_id'])!,
      quantity: attachedDatabase.typeMapping
          .read(DriftSqlType.double, data['${effectivePrefix}quantity'])!,
    );
  }

  @override
  $OwnerRecipeLinesTable createAlias(String alias) {
    return $OwnerRecipeLinesTable(attachedDatabase, alias);
  }
}

class OwnerRecipeLine extends DataClass implements Insertable<OwnerRecipeLine> {
  final String productId;
  final String ingredientId;
  final double quantity;
  const OwnerRecipeLine(
      {required this.productId,
      required this.ingredientId,
      required this.quantity});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['product_id'] = Variable<String>(productId);
    map['ingredient_id'] = Variable<String>(ingredientId);
    map['quantity'] = Variable<double>(quantity);
    return map;
  }

  OwnerRecipeLinesCompanion toCompanion(bool nullToAbsent) {
    return OwnerRecipeLinesCompanion(
      productId: Value(productId),
      ingredientId: Value(ingredientId),
      quantity: Value(quantity),
    );
  }

  factory OwnerRecipeLine.fromJson(Map<String, dynamic> json,
      {ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return OwnerRecipeLine(
      productId: serializer.fromJson<String>(json['productId']),
      ingredientId: serializer.fromJson<String>(json['ingredientId']),
      quantity: serializer.fromJson<double>(json['quantity']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'productId': serializer.toJson<String>(productId),
      'ingredientId': serializer.toJson<String>(ingredientId),
      'quantity': serializer.toJson<double>(quantity),
    };
  }

  OwnerRecipeLine copyWith(
          {String? productId, String? ingredientId, double? quantity}) =>
      OwnerRecipeLine(
        productId: productId ?? this.productId,
        ingredientId: ingredientId ?? this.ingredientId,
        quantity: quantity ?? this.quantity,
      );
  OwnerRecipeLine copyWithCompanion(OwnerRecipeLinesCompanion data) {
    return OwnerRecipeLine(
      productId: data.productId.present ? data.productId.value : this.productId,
      ingredientId: data.ingredientId.present
          ? data.ingredientId.value
          : this.ingredientId,
      quantity: data.quantity.present ? data.quantity.value : this.quantity,
    );
  }

  @override
  String toString() {
    return (StringBuffer('OwnerRecipeLine(')
          ..write('productId: $productId, ')
          ..write('ingredientId: $ingredientId, ')
          ..write('quantity: $quantity')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(productId, ingredientId, quantity);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is OwnerRecipeLine &&
          other.productId == this.productId &&
          other.ingredientId == this.ingredientId &&
          other.quantity == this.quantity);
}

class OwnerRecipeLinesCompanion extends UpdateCompanion<OwnerRecipeLine> {
  final Value<String> productId;
  final Value<String> ingredientId;
  final Value<double> quantity;
  final Value<int> rowid;
  const OwnerRecipeLinesCompanion({
    this.productId = const Value.absent(),
    this.ingredientId = const Value.absent(),
    this.quantity = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  OwnerRecipeLinesCompanion.insert({
    required String productId,
    required String ingredientId,
    required double quantity,
    this.rowid = const Value.absent(),
  })  : productId = Value(productId),
        ingredientId = Value(ingredientId),
        quantity = Value(quantity);
  static Insertable<OwnerRecipeLine> custom({
    Expression<String>? productId,
    Expression<String>? ingredientId,
    Expression<double>? quantity,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (productId != null) 'product_id': productId,
      if (ingredientId != null) 'ingredient_id': ingredientId,
      if (quantity != null) 'quantity': quantity,
      if (rowid != null) 'rowid': rowid,
    });
  }

  OwnerRecipeLinesCompanion copyWith(
      {Value<String>? productId,
      Value<String>? ingredientId,
      Value<double>? quantity,
      Value<int>? rowid}) {
    return OwnerRecipeLinesCompanion(
      productId: productId ?? this.productId,
      ingredientId: ingredientId ?? this.ingredientId,
      quantity: quantity ?? this.quantity,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (productId.present) {
      map['product_id'] = Variable<String>(productId.value);
    }
    if (ingredientId.present) {
      map['ingredient_id'] = Variable<String>(ingredientId.value);
    }
    if (quantity.present) {
      map['quantity'] = Variable<double>(quantity.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('OwnerRecipeLinesCompanion(')
          ..write('productId: $productId, ')
          ..write('ingredientId: $ingredientId, ')
          ..write('quantity: $quantity, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

abstract class _$AppDatabase extends GeneratedDatabase {
  _$AppDatabase(QueryExecutor e) : super(e);
  $AppDatabaseManager get managers => $AppDatabaseManager(this);
  late final $PendingOrderOutboxTable pendingOrderOutbox =
      $PendingOrderOutboxTable(this);
  late final $ServerMenuCacheTable serverMenuCache =
      $ServerMenuCacheTable(this);
  late final $MenuPricingEntriesTable menuPricingEntries =
      $MenuPricingEntriesTable(this);
  late final $OwnerIngredientEntriesTable ownerIngredientEntries =
      $OwnerIngredientEntriesTable(this);
  late final $OwnerRecipeLinesTable ownerRecipeLines =
      $OwnerRecipeLinesTable(this);
  @override
  Iterable<TableInfo<Table, Object?>> get allTables =>
      allSchemaEntities.whereType<TableInfo<Table, Object?>>();
  @override
  List<DatabaseSchemaEntity> get allSchemaEntities => [
        pendingOrderOutbox,
        serverMenuCache,
        menuPricingEntries,
        ownerIngredientEntries,
        ownerRecipeLines
      ];
}

typedef $$PendingOrderOutboxTableCreateCompanionBuilder
    = PendingOrderOutboxCompanion Function({
  required String idempotencyKey,
  required String payloadJson,
  required DateTime createdAt,
  Value<DateTime?> lastAttemptAt,
  Value<int> attemptCount,
  Value<String> fulfillmentStatus,
  Value<String> syncStatus,
  Value<int?> cashAmountReceived,
  Value<int?> cashChange,
  Value<bool> hasServerCopy,
  Value<bool> needsFulfillmentSync,
  Value<int> rowid,
});
typedef $$PendingOrderOutboxTableUpdateCompanionBuilder
    = PendingOrderOutboxCompanion Function({
  Value<String> idempotencyKey,
  Value<String> payloadJson,
  Value<DateTime> createdAt,
  Value<DateTime?> lastAttemptAt,
  Value<int> attemptCount,
  Value<String> fulfillmentStatus,
  Value<String> syncStatus,
  Value<int?> cashAmountReceived,
  Value<int?> cashChange,
  Value<bool> hasServerCopy,
  Value<bool> needsFulfillmentSync,
  Value<int> rowid,
});

class $$PendingOrderOutboxTableFilterComposer
    extends Composer<_$AppDatabase, $PendingOrderOutboxTable> {
  $$PendingOrderOutboxTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get idempotencyKey => $composableBuilder(
      column: $table.idempotencyKey,
      builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get payloadJson => $composableBuilder(
      column: $table.payloadJson, builder: (column) => ColumnFilters(column));

  ColumnFilters<DateTime> get createdAt => $composableBuilder(
      column: $table.createdAt, builder: (column) => ColumnFilters(column));

  ColumnFilters<DateTime> get lastAttemptAt => $composableBuilder(
      column: $table.lastAttemptAt, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get attemptCount => $composableBuilder(
      column: $table.attemptCount, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get fulfillmentStatus => $composableBuilder(
      column: $table.fulfillmentStatus,
      builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get syncStatus => $composableBuilder(
      column: $table.syncStatus, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get cashAmountReceived => $composableBuilder(
      column: $table.cashAmountReceived,
      builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get cashChange => $composableBuilder(
      column: $table.cashChange, builder: (column) => ColumnFilters(column));

  ColumnFilters<bool> get hasServerCopy => $composableBuilder(
      column: $table.hasServerCopy, builder: (column) => ColumnFilters(column));

  ColumnFilters<bool> get needsFulfillmentSync => $composableBuilder(
      column: $table.needsFulfillmentSync,
      builder: (column) => ColumnFilters(column));
}

class $$PendingOrderOutboxTableOrderingComposer
    extends Composer<_$AppDatabase, $PendingOrderOutboxTable> {
  $$PendingOrderOutboxTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get idempotencyKey => $composableBuilder(
      column: $table.idempotencyKey,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get payloadJson => $composableBuilder(
      column: $table.payloadJson, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<DateTime> get createdAt => $composableBuilder(
      column: $table.createdAt, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<DateTime> get lastAttemptAt => $composableBuilder(
      column: $table.lastAttemptAt,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get attemptCount => $composableBuilder(
      column: $table.attemptCount,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get fulfillmentStatus => $composableBuilder(
      column: $table.fulfillmentStatus,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get syncStatus => $composableBuilder(
      column: $table.syncStatus, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get cashAmountReceived => $composableBuilder(
      column: $table.cashAmountReceived,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get cashChange => $composableBuilder(
      column: $table.cashChange, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<bool> get hasServerCopy => $composableBuilder(
      column: $table.hasServerCopy,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<bool> get needsFulfillmentSync => $composableBuilder(
      column: $table.needsFulfillmentSync,
      builder: (column) => ColumnOrderings(column));
}

class $$PendingOrderOutboxTableAnnotationComposer
    extends Composer<_$AppDatabase, $PendingOrderOutboxTable> {
  $$PendingOrderOutboxTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get idempotencyKey => $composableBuilder(
      column: $table.idempotencyKey, builder: (column) => column);

  GeneratedColumn<String> get payloadJson => $composableBuilder(
      column: $table.payloadJson, builder: (column) => column);

  GeneratedColumn<DateTime> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  GeneratedColumn<DateTime> get lastAttemptAt => $composableBuilder(
      column: $table.lastAttemptAt, builder: (column) => column);

  GeneratedColumn<int> get attemptCount => $composableBuilder(
      column: $table.attemptCount, builder: (column) => column);

  GeneratedColumn<String> get fulfillmentStatus => $composableBuilder(
      column: $table.fulfillmentStatus, builder: (column) => column);

  GeneratedColumn<String> get syncStatus => $composableBuilder(
      column: $table.syncStatus, builder: (column) => column);

  GeneratedColumn<int> get cashAmountReceived => $composableBuilder(
      column: $table.cashAmountReceived, builder: (column) => column);

  GeneratedColumn<int> get cashChange => $composableBuilder(
      column: $table.cashChange, builder: (column) => column);

  GeneratedColumn<bool> get hasServerCopy => $composableBuilder(
      column: $table.hasServerCopy, builder: (column) => column);

  GeneratedColumn<bool> get needsFulfillmentSync => $composableBuilder(
      column: $table.needsFulfillmentSync, builder: (column) => column);
}

class $$PendingOrderOutboxTableTableManager extends RootTableManager<
    _$AppDatabase,
    $PendingOrderOutboxTable,
    PendingOrderOutboxData,
    $$PendingOrderOutboxTableFilterComposer,
    $$PendingOrderOutboxTableOrderingComposer,
    $$PendingOrderOutboxTableAnnotationComposer,
    $$PendingOrderOutboxTableCreateCompanionBuilder,
    $$PendingOrderOutboxTableUpdateCompanionBuilder,
    (
      PendingOrderOutboxData,
      BaseReferences<_$AppDatabase, $PendingOrderOutboxTable,
          PendingOrderOutboxData>
    ),
    PendingOrderOutboxData,
    PrefetchHooks Function()> {
  $$PendingOrderOutboxTableTableManager(
      _$AppDatabase db, $PendingOrderOutboxTable table)
      : super(TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$PendingOrderOutboxTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$PendingOrderOutboxTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$PendingOrderOutboxTableAnnotationComposer(
                  $db: db, $table: table),
          updateCompanionCallback: ({
            Value<String> idempotencyKey = const Value.absent(),
            Value<String> payloadJson = const Value.absent(),
            Value<DateTime> createdAt = const Value.absent(),
            Value<DateTime?> lastAttemptAt = const Value.absent(),
            Value<int> attemptCount = const Value.absent(),
            Value<String> fulfillmentStatus = const Value.absent(),
            Value<String> syncStatus = const Value.absent(),
            Value<int?> cashAmountReceived = const Value.absent(),
            Value<int?> cashChange = const Value.absent(),
            Value<bool> hasServerCopy = const Value.absent(),
            Value<bool> needsFulfillmentSync = const Value.absent(),
            Value<int> rowid = const Value.absent(),
          }) =>
              PendingOrderOutboxCompanion(
            idempotencyKey: idempotencyKey,
            payloadJson: payloadJson,
            createdAt: createdAt,
            lastAttemptAt: lastAttemptAt,
            attemptCount: attemptCount,
            fulfillmentStatus: fulfillmentStatus,
            syncStatus: syncStatus,
            cashAmountReceived: cashAmountReceived,
            cashChange: cashChange,
            hasServerCopy: hasServerCopy,
            needsFulfillmentSync: needsFulfillmentSync,
            rowid: rowid,
          ),
          createCompanionCallback: ({
            required String idempotencyKey,
            required String payloadJson,
            required DateTime createdAt,
            Value<DateTime?> lastAttemptAt = const Value.absent(),
            Value<int> attemptCount = const Value.absent(),
            Value<String> fulfillmentStatus = const Value.absent(),
            Value<String> syncStatus = const Value.absent(),
            Value<int?> cashAmountReceived = const Value.absent(),
            Value<int?> cashChange = const Value.absent(),
            Value<bool> hasServerCopy = const Value.absent(),
            Value<bool> needsFulfillmentSync = const Value.absent(),
            Value<int> rowid = const Value.absent(),
          }) =>
              PendingOrderOutboxCompanion.insert(
            idempotencyKey: idempotencyKey,
            payloadJson: payloadJson,
            createdAt: createdAt,
            lastAttemptAt: lastAttemptAt,
            attemptCount: attemptCount,
            fulfillmentStatus: fulfillmentStatus,
            syncStatus: syncStatus,
            cashAmountReceived: cashAmountReceived,
            cashChange: cashChange,
            hasServerCopy: hasServerCopy,
            needsFulfillmentSync: needsFulfillmentSync,
            rowid: rowid,
          ),
          withReferenceMapper: (p0) => p0
              .map((e) => (
                    e.readTable<$PendingOrderOutboxTable,
                        PendingOrderOutboxData>(table),
                    BaseReferences<_$AppDatabase, $PendingOrderOutboxTable,
                        PendingOrderOutboxData>(db, table, e)
                  ))
              .toList(),
          prefetchHooksCallback: null,
        ));
}

typedef $$PendingOrderOutboxTableProcessedTableManager = ProcessedTableManager<
    _$AppDatabase,
    $PendingOrderOutboxTable,
    PendingOrderOutboxData,
    $$PendingOrderOutboxTableFilterComposer,
    $$PendingOrderOutboxTableOrderingComposer,
    $$PendingOrderOutboxTableAnnotationComposer,
    $$PendingOrderOutboxTableCreateCompanionBuilder,
    $$PendingOrderOutboxTableUpdateCompanionBuilder,
    (
      PendingOrderOutboxData,
      BaseReferences<_$AppDatabase, $PendingOrderOutboxTable,
          PendingOrderOutboxData>
    ),
    PendingOrderOutboxData,
    PrefetchHooks Function()>;
typedef $$ServerMenuCacheTableCreateCompanionBuilder = ServerMenuCacheCompanion
    Function({
  required String code,
  required String payloadJson,
  Value<int> rowid,
});
typedef $$ServerMenuCacheTableUpdateCompanionBuilder = ServerMenuCacheCompanion
    Function({
  Value<String> code,
  Value<String> payloadJson,
  Value<int> rowid,
});

class $$ServerMenuCacheTableFilterComposer
    extends Composer<_$AppDatabase, $ServerMenuCacheTable> {
  $$ServerMenuCacheTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get code => $composableBuilder(
      column: $table.code, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get payloadJson => $composableBuilder(
      column: $table.payloadJson, builder: (column) => ColumnFilters(column));
}

class $$ServerMenuCacheTableOrderingComposer
    extends Composer<_$AppDatabase, $ServerMenuCacheTable> {
  $$ServerMenuCacheTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get code => $composableBuilder(
      column: $table.code, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get payloadJson => $composableBuilder(
      column: $table.payloadJson, builder: (column) => ColumnOrderings(column));
}

class $$ServerMenuCacheTableAnnotationComposer
    extends Composer<_$AppDatabase, $ServerMenuCacheTable> {
  $$ServerMenuCacheTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get code =>
      $composableBuilder(column: $table.code, builder: (column) => column);

  GeneratedColumn<String> get payloadJson => $composableBuilder(
      column: $table.payloadJson, builder: (column) => column);
}

class $$ServerMenuCacheTableTableManager extends RootTableManager<
    _$AppDatabase,
    $ServerMenuCacheTable,
    ServerMenuCacheData,
    $$ServerMenuCacheTableFilterComposer,
    $$ServerMenuCacheTableOrderingComposer,
    $$ServerMenuCacheTableAnnotationComposer,
    $$ServerMenuCacheTableCreateCompanionBuilder,
    $$ServerMenuCacheTableUpdateCompanionBuilder,
    (
      ServerMenuCacheData,
      BaseReferences<_$AppDatabase, $ServerMenuCacheTable, ServerMenuCacheData>
    ),
    ServerMenuCacheData,
    PrefetchHooks Function()> {
  $$ServerMenuCacheTableTableManager(
      _$AppDatabase db, $ServerMenuCacheTable table)
      : super(TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$ServerMenuCacheTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$ServerMenuCacheTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$ServerMenuCacheTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback: ({
            Value<String> code = const Value.absent(),
            Value<String> payloadJson = const Value.absent(),
            Value<int> rowid = const Value.absent(),
          }) =>
              ServerMenuCacheCompanion(
            code: code,
            payloadJson: payloadJson,
            rowid: rowid,
          ),
          createCompanionCallback: ({
            required String code,
            required String payloadJson,
            Value<int> rowid = const Value.absent(),
          }) =>
              ServerMenuCacheCompanion.insert(
            code: code,
            payloadJson: payloadJson,
            rowid: rowid,
          ),
          withReferenceMapper: (p0) => p0
              .map((e) => (
                    e.readTable<$ServerMenuCacheTable, ServerMenuCacheData>(
                        table),
                    BaseReferences<_$AppDatabase, $ServerMenuCacheTable,
                        ServerMenuCacheData>(db, table, e)
                  ))
              .toList(),
          prefetchHooksCallback: null,
        ));
}

typedef $$ServerMenuCacheTableProcessedTableManager = ProcessedTableManager<
    _$AppDatabase,
    $ServerMenuCacheTable,
    ServerMenuCacheData,
    $$ServerMenuCacheTableFilterComposer,
    $$ServerMenuCacheTableOrderingComposer,
    $$ServerMenuCacheTableAnnotationComposer,
    $$ServerMenuCacheTableCreateCompanionBuilder,
    $$ServerMenuCacheTableUpdateCompanionBuilder,
    (
      ServerMenuCacheData,
      BaseReferences<_$AppDatabase, $ServerMenuCacheTable, ServerMenuCacheData>
    ),
    ServerMenuCacheData,
    PrefetchHooks Function()>;
typedef $$MenuPricingEntriesTableCreateCompanionBuilder
    = MenuPricingEntriesCompanion Function({
  required String productId,
  required int hpp,
  Value<int> targetMarginPercent,
  required int salePrice,
  Value<int> rowid,
});
typedef $$MenuPricingEntriesTableUpdateCompanionBuilder
    = MenuPricingEntriesCompanion Function({
  Value<String> productId,
  Value<int> hpp,
  Value<int> targetMarginPercent,
  Value<int> salePrice,
  Value<int> rowid,
});

class $$MenuPricingEntriesTableFilterComposer
    extends Composer<_$AppDatabase, $MenuPricingEntriesTable> {
  $$MenuPricingEntriesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get productId => $composableBuilder(
      column: $table.productId, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get hpp => $composableBuilder(
      column: $table.hpp, builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get targetMarginPercent => $composableBuilder(
      column: $table.targetMarginPercent,
      builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get salePrice => $composableBuilder(
      column: $table.salePrice, builder: (column) => ColumnFilters(column));
}

class $$MenuPricingEntriesTableOrderingComposer
    extends Composer<_$AppDatabase, $MenuPricingEntriesTable> {
  $$MenuPricingEntriesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get productId => $composableBuilder(
      column: $table.productId, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get hpp => $composableBuilder(
      column: $table.hpp, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get targetMarginPercent => $composableBuilder(
      column: $table.targetMarginPercent,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get salePrice => $composableBuilder(
      column: $table.salePrice, builder: (column) => ColumnOrderings(column));
}

class $$MenuPricingEntriesTableAnnotationComposer
    extends Composer<_$AppDatabase, $MenuPricingEntriesTable> {
  $$MenuPricingEntriesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get productId =>
      $composableBuilder(column: $table.productId, builder: (column) => column);

  GeneratedColumn<int> get hpp =>
      $composableBuilder(column: $table.hpp, builder: (column) => column);

  GeneratedColumn<int> get targetMarginPercent => $composableBuilder(
      column: $table.targetMarginPercent, builder: (column) => column);

  GeneratedColumn<int> get salePrice =>
      $composableBuilder(column: $table.salePrice, builder: (column) => column);
}

class $$MenuPricingEntriesTableTableManager extends RootTableManager<
    _$AppDatabase,
    $MenuPricingEntriesTable,
    MenuPricingEntry,
    $$MenuPricingEntriesTableFilterComposer,
    $$MenuPricingEntriesTableOrderingComposer,
    $$MenuPricingEntriesTableAnnotationComposer,
    $$MenuPricingEntriesTableCreateCompanionBuilder,
    $$MenuPricingEntriesTableUpdateCompanionBuilder,
    (
      MenuPricingEntry,
      BaseReferences<_$AppDatabase, $MenuPricingEntriesTable, MenuPricingEntry>
    ),
    MenuPricingEntry,
    PrefetchHooks Function()> {
  $$MenuPricingEntriesTableTableManager(
      _$AppDatabase db, $MenuPricingEntriesTable table)
      : super(TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$MenuPricingEntriesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$MenuPricingEntriesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$MenuPricingEntriesTableAnnotationComposer(
                  $db: db, $table: table),
          updateCompanionCallback: ({
            Value<String> productId = const Value.absent(),
            Value<int> hpp = const Value.absent(),
            Value<int> targetMarginPercent = const Value.absent(),
            Value<int> salePrice = const Value.absent(),
            Value<int> rowid = const Value.absent(),
          }) =>
              MenuPricingEntriesCompanion(
            productId: productId,
            hpp: hpp,
            targetMarginPercent: targetMarginPercent,
            salePrice: salePrice,
            rowid: rowid,
          ),
          createCompanionCallback: ({
            required String productId,
            required int hpp,
            Value<int> targetMarginPercent = const Value.absent(),
            required int salePrice,
            Value<int> rowid = const Value.absent(),
          }) =>
              MenuPricingEntriesCompanion.insert(
            productId: productId,
            hpp: hpp,
            targetMarginPercent: targetMarginPercent,
            salePrice: salePrice,
            rowid: rowid,
          ),
          withReferenceMapper: (p0) => p0
              .map((e) => (
                    e.readTable<$MenuPricingEntriesTable, MenuPricingEntry>(
                        table),
                    BaseReferences<_$AppDatabase, $MenuPricingEntriesTable,
                        MenuPricingEntry>(db, table, e)
                  ))
              .toList(),
          prefetchHooksCallback: null,
        ));
}

typedef $$MenuPricingEntriesTableProcessedTableManager = ProcessedTableManager<
    _$AppDatabase,
    $MenuPricingEntriesTable,
    MenuPricingEntry,
    $$MenuPricingEntriesTableFilterComposer,
    $$MenuPricingEntriesTableOrderingComposer,
    $$MenuPricingEntriesTableAnnotationComposer,
    $$MenuPricingEntriesTableCreateCompanionBuilder,
    $$MenuPricingEntriesTableUpdateCompanionBuilder,
    (
      MenuPricingEntry,
      BaseReferences<_$AppDatabase, $MenuPricingEntriesTable, MenuPricingEntry>
    ),
    MenuPricingEntry,
    PrefetchHooks Function()>;
typedef $$OwnerIngredientEntriesTableCreateCompanionBuilder
    = OwnerIngredientEntriesCompanion Function({
  required String id,
  required String name,
  required double packageQuantity,
  required int packagePrice,
  required String unit,
  Value<int> rowid,
});
typedef $$OwnerIngredientEntriesTableUpdateCompanionBuilder
    = OwnerIngredientEntriesCompanion Function({
  Value<String> id,
  Value<String> name,
  Value<double> packageQuantity,
  Value<int> packagePrice,
  Value<String> unit,
  Value<int> rowid,
});

final class $$OwnerIngredientEntriesTableReferences extends BaseReferences<
    _$AppDatabase, $OwnerIngredientEntriesTable, OwnerIngredientEntry> {
  $$OwnerIngredientEntriesTableReferences(
      super.$_db, super.$_table, super.$_typedResult);

  static MultiTypedResultKey<$OwnerRecipeLinesTable,
      List<OwnerRecipeLine>> _ownerRecipeLinesRefsTable(
          _$AppDatabase db) =>
      MultiTypedResultKey.fromTable(db.ownerRecipeLines,
          aliasName:
              'owner_ingredient_entries__id__owner_recipe_lines__ingredient_id');

  $$OwnerRecipeLinesTableProcessedTableManager get ownerRecipeLinesRefs {
    final manager =
        $$OwnerRecipeLinesTableTableManager($_db, $_db.ownerRecipeLines).filter(
            (f) => f.ingredientId.id.sqlEquals($_itemColumn<String>('id')!));

    final cache =
        $_typedResult.readTableOrNull(_ownerRecipeLinesRefsTable($_db));
    return ProcessedTableManager(
        manager.$state.copyWith(prefetchedData: cache));
  }
}

class $$OwnerIngredientEntriesTableFilterComposer
    extends Composer<_$AppDatabase, $OwnerIngredientEntriesTable> {
  $$OwnerIngredientEntriesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
      column: $table.id, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get name => $composableBuilder(
      column: $table.name, builder: (column) => ColumnFilters(column));

  ColumnFilters<double> get packageQuantity => $composableBuilder(
      column: $table.packageQuantity,
      builder: (column) => ColumnFilters(column));

  ColumnFilters<int> get packagePrice => $composableBuilder(
      column: $table.packagePrice, builder: (column) => ColumnFilters(column));

  ColumnFilters<String> get unit => $composableBuilder(
      column: $table.unit, builder: (column) => ColumnFilters(column));

  Expression<bool> ownerRecipeLinesRefs(
      Expression<bool> Function($$OwnerRecipeLinesTableFilterComposer f) f) {
    final $$OwnerRecipeLinesTableFilterComposer composer = $composerBuilder(
        composer: this,
        getCurrentColumn: (t) => t.id,
        referencedTable: $db.ownerRecipeLines,
        getReferencedColumn: (t) => t.ingredientId,
        builder: (joinBuilder,
                {$addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer}) =>
            $$OwnerRecipeLinesTableFilterComposer(
              $db: $db,
              $table: $db.ownerRecipeLines,
              $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
              joinBuilder: joinBuilder,
              $removeJoinBuilderFromRootComposer:
                  $removeJoinBuilderFromRootComposer,
            ));
    return f(composer);
  }
}

class $$OwnerIngredientEntriesTableOrderingComposer
    extends Composer<_$AppDatabase, $OwnerIngredientEntriesTable> {
  $$OwnerIngredientEntriesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
      column: $table.id, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get name => $composableBuilder(
      column: $table.name, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<double> get packageQuantity => $composableBuilder(
      column: $table.packageQuantity,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<int> get packagePrice => $composableBuilder(
      column: $table.packagePrice,
      builder: (column) => ColumnOrderings(column));

  ColumnOrderings<String> get unit => $composableBuilder(
      column: $table.unit, builder: (column) => ColumnOrderings(column));
}

class $$OwnerIngredientEntriesTableAnnotationComposer
    extends Composer<_$AppDatabase, $OwnerIngredientEntriesTable> {
  $$OwnerIngredientEntriesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get name =>
      $composableBuilder(column: $table.name, builder: (column) => column);

  GeneratedColumn<double> get packageQuantity => $composableBuilder(
      column: $table.packageQuantity, builder: (column) => column);

  GeneratedColumn<int> get packagePrice => $composableBuilder(
      column: $table.packagePrice, builder: (column) => column);

  GeneratedColumn<String> get unit =>
      $composableBuilder(column: $table.unit, builder: (column) => column);

  Expression<T> ownerRecipeLinesRefs<T extends Object>(
      Expression<T> Function($$OwnerRecipeLinesTableAnnotationComposer a) f) {
    final $$OwnerRecipeLinesTableAnnotationComposer composer = $composerBuilder(
        composer: this,
        getCurrentColumn: (t) => t.id,
        referencedTable: $db.ownerRecipeLines,
        getReferencedColumn: (t) => t.ingredientId,
        builder: (joinBuilder,
                {$addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer}) =>
            $$OwnerRecipeLinesTableAnnotationComposer(
              $db: $db,
              $table: $db.ownerRecipeLines,
              $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
              joinBuilder: joinBuilder,
              $removeJoinBuilderFromRootComposer:
                  $removeJoinBuilderFromRootComposer,
            ));
    return f(composer);
  }
}

class $$OwnerIngredientEntriesTableTableManager extends RootTableManager<
    _$AppDatabase,
    $OwnerIngredientEntriesTable,
    OwnerIngredientEntry,
    $$OwnerIngredientEntriesTableFilterComposer,
    $$OwnerIngredientEntriesTableOrderingComposer,
    $$OwnerIngredientEntriesTableAnnotationComposer,
    $$OwnerIngredientEntriesTableCreateCompanionBuilder,
    $$OwnerIngredientEntriesTableUpdateCompanionBuilder,
    (OwnerIngredientEntry, $$OwnerIngredientEntriesTableReferences),
    OwnerIngredientEntry,
    PrefetchHooks Function({bool ownerRecipeLinesRefs})> {
  $$OwnerIngredientEntriesTableTableManager(
      _$AppDatabase db, $OwnerIngredientEntriesTable table)
      : super(TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$OwnerIngredientEntriesTableFilterComposer(
                  $db: db, $table: table),
          createOrderingComposer: () =>
              $$OwnerIngredientEntriesTableOrderingComposer(
                  $db: db, $table: table),
          createComputedFieldComposer: () =>
              $$OwnerIngredientEntriesTableAnnotationComposer(
                  $db: db, $table: table),
          updateCompanionCallback: ({
            Value<String> id = const Value.absent(),
            Value<String> name = const Value.absent(),
            Value<double> packageQuantity = const Value.absent(),
            Value<int> packagePrice = const Value.absent(),
            Value<String> unit = const Value.absent(),
            Value<int> rowid = const Value.absent(),
          }) =>
              OwnerIngredientEntriesCompanion(
            id: id,
            name: name,
            packageQuantity: packageQuantity,
            packagePrice: packagePrice,
            unit: unit,
            rowid: rowid,
          ),
          createCompanionCallback: ({
            required String id,
            required String name,
            required double packageQuantity,
            required int packagePrice,
            required String unit,
            Value<int> rowid = const Value.absent(),
          }) =>
              OwnerIngredientEntriesCompanion.insert(
            id: id,
            name: name,
            packageQuantity: packageQuantity,
            packagePrice: packagePrice,
            unit: unit,
            rowid: rowid,
          ),
          withReferenceMapper: (p0) => p0
              .map((e) => (
                    e.readTable<$OwnerIngredientEntriesTable,
                        OwnerIngredientEntry>(table),
                    $$OwnerIngredientEntriesTableReferences(db, table, e)
                  ))
              .toList(),
          prefetchHooksCallback: ({ownerRecipeLinesRefs = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [
                if (ownerRecipeLinesRefs) db.ownerRecipeLines
              ],
              addJoins: null,
              getPrefetchedDataCallback: (items) async {
                return [
                  if (ownerRecipeLinesRefs)
                    await $_getPrefetchedData<OwnerIngredientEntry,
                            $OwnerIngredientEntriesTable, OwnerRecipeLine>(
                        currentTable: table,
                        referencedTable: $$OwnerIngredientEntriesTableReferences
                            ._ownerRecipeLinesRefsTable(db),
                        managerFromTypedResult: (p0) =>
                            $$OwnerIngredientEntriesTableReferences(
                                    db, table, p0)
                                .ownerRecipeLinesRefs,
                        referencedItemsForCurrentItem:
                            (item, referencedItems) => referencedItems
                                .where((e) => e.ingredientId == item.id),
                        typedResults: items)
                ];
              },
            );
          },
        ));
}

typedef $$OwnerIngredientEntriesTableProcessedTableManager
    = ProcessedTableManager<
        _$AppDatabase,
        $OwnerIngredientEntriesTable,
        OwnerIngredientEntry,
        $$OwnerIngredientEntriesTableFilterComposer,
        $$OwnerIngredientEntriesTableOrderingComposer,
        $$OwnerIngredientEntriesTableAnnotationComposer,
        $$OwnerIngredientEntriesTableCreateCompanionBuilder,
        $$OwnerIngredientEntriesTableUpdateCompanionBuilder,
        (OwnerIngredientEntry, $$OwnerIngredientEntriesTableReferences),
        OwnerIngredientEntry,
        PrefetchHooks Function({bool ownerRecipeLinesRefs})>;
typedef $$OwnerRecipeLinesTableCreateCompanionBuilder
    = OwnerRecipeLinesCompanion Function({
  required String productId,
  required String ingredientId,
  required double quantity,
  Value<int> rowid,
});
typedef $$OwnerRecipeLinesTableUpdateCompanionBuilder
    = OwnerRecipeLinesCompanion Function({
  Value<String> productId,
  Value<String> ingredientId,
  Value<double> quantity,
  Value<int> rowid,
});

final class $$OwnerRecipeLinesTableReferences extends BaseReferences<
    _$AppDatabase, $OwnerRecipeLinesTable, OwnerRecipeLine> {
  $$OwnerRecipeLinesTableReferences(
      super.$_db, super.$_table, super.$_typedResult);

  static $OwnerIngredientEntriesTable _ingredientIdTable(_$AppDatabase db) =>
      db.ownerIngredientEntries.createAlias(
          'owner_recipe_lines__ingredient_id__owner_ingredient_entries__id');

  $$OwnerIngredientEntriesTableProcessedTableManager get ingredientId {
    final $_column = $_itemColumn<String>('ingredient_id')!;

    final manager = $$OwnerIngredientEntriesTableTableManager(
            $_db, $_db.ownerIngredientEntries)
        .filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_ingredientIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
        manager.$state.copyWith(prefetchedData: [item]));
  }
}

class $$OwnerRecipeLinesTableFilterComposer
    extends Composer<_$AppDatabase, $OwnerRecipeLinesTable> {
  $$OwnerRecipeLinesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get productId => $composableBuilder(
      column: $table.productId, builder: (column) => ColumnFilters(column));

  ColumnFilters<double> get quantity => $composableBuilder(
      column: $table.quantity, builder: (column) => ColumnFilters(column));

  $$OwnerIngredientEntriesTableFilterComposer get ingredientId {
    final $$OwnerIngredientEntriesTableFilterComposer composer =
        $composerBuilder(
            composer: this,
            getCurrentColumn: (t) => t.ingredientId,
            referencedTable: $db.ownerIngredientEntries,
            getReferencedColumn: (t) => t.id,
            builder: (joinBuilder,
                    {$addJoinBuilderToRootComposer,
                    $removeJoinBuilderFromRootComposer}) =>
                $$OwnerIngredientEntriesTableFilterComposer(
                  $db: $db,
                  $table: $db.ownerIngredientEntries,
                  $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
                  joinBuilder: joinBuilder,
                  $removeJoinBuilderFromRootComposer:
                      $removeJoinBuilderFromRootComposer,
                ));
    return composer;
  }
}

class $$OwnerRecipeLinesTableOrderingComposer
    extends Composer<_$AppDatabase, $OwnerRecipeLinesTable> {
  $$OwnerRecipeLinesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get productId => $composableBuilder(
      column: $table.productId, builder: (column) => ColumnOrderings(column));

  ColumnOrderings<double> get quantity => $composableBuilder(
      column: $table.quantity, builder: (column) => ColumnOrderings(column));

  $$OwnerIngredientEntriesTableOrderingComposer get ingredientId {
    final $$OwnerIngredientEntriesTableOrderingComposer composer =
        $composerBuilder(
            composer: this,
            getCurrentColumn: (t) => t.ingredientId,
            referencedTable: $db.ownerIngredientEntries,
            getReferencedColumn: (t) => t.id,
            builder: (joinBuilder,
                    {$addJoinBuilderToRootComposer,
                    $removeJoinBuilderFromRootComposer}) =>
                $$OwnerIngredientEntriesTableOrderingComposer(
                  $db: $db,
                  $table: $db.ownerIngredientEntries,
                  $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
                  joinBuilder: joinBuilder,
                  $removeJoinBuilderFromRootComposer:
                      $removeJoinBuilderFromRootComposer,
                ));
    return composer;
  }
}

class $$OwnerRecipeLinesTableAnnotationComposer
    extends Composer<_$AppDatabase, $OwnerRecipeLinesTable> {
  $$OwnerRecipeLinesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get productId =>
      $composableBuilder(column: $table.productId, builder: (column) => column);

  GeneratedColumn<double> get quantity =>
      $composableBuilder(column: $table.quantity, builder: (column) => column);

  $$OwnerIngredientEntriesTableAnnotationComposer get ingredientId {
    final $$OwnerIngredientEntriesTableAnnotationComposer composer =
        $composerBuilder(
            composer: this,
            getCurrentColumn: (t) => t.ingredientId,
            referencedTable: $db.ownerIngredientEntries,
            getReferencedColumn: (t) => t.id,
            builder: (joinBuilder,
                    {$addJoinBuilderToRootComposer,
                    $removeJoinBuilderFromRootComposer}) =>
                $$OwnerIngredientEntriesTableAnnotationComposer(
                  $db: $db,
                  $table: $db.ownerIngredientEntries,
                  $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
                  joinBuilder: joinBuilder,
                  $removeJoinBuilderFromRootComposer:
                      $removeJoinBuilderFromRootComposer,
                ));
    return composer;
  }
}

class $$OwnerRecipeLinesTableTableManager extends RootTableManager<
    _$AppDatabase,
    $OwnerRecipeLinesTable,
    OwnerRecipeLine,
    $$OwnerRecipeLinesTableFilterComposer,
    $$OwnerRecipeLinesTableOrderingComposer,
    $$OwnerRecipeLinesTableAnnotationComposer,
    $$OwnerRecipeLinesTableCreateCompanionBuilder,
    $$OwnerRecipeLinesTableUpdateCompanionBuilder,
    (OwnerRecipeLine, $$OwnerRecipeLinesTableReferences),
    OwnerRecipeLine,
    PrefetchHooks Function({bool ingredientId})> {
  $$OwnerRecipeLinesTableTableManager(
      _$AppDatabase db, $OwnerRecipeLinesTable table)
      : super(TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$OwnerRecipeLinesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$OwnerRecipeLinesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$OwnerRecipeLinesTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback: ({
            Value<String> productId = const Value.absent(),
            Value<String> ingredientId = const Value.absent(),
            Value<double> quantity = const Value.absent(),
            Value<int> rowid = const Value.absent(),
          }) =>
              OwnerRecipeLinesCompanion(
            productId: productId,
            ingredientId: ingredientId,
            quantity: quantity,
            rowid: rowid,
          ),
          createCompanionCallback: ({
            required String productId,
            required String ingredientId,
            required double quantity,
            Value<int> rowid = const Value.absent(),
          }) =>
              OwnerRecipeLinesCompanion.insert(
            productId: productId,
            ingredientId: ingredientId,
            quantity: quantity,
            rowid: rowid,
          ),
          withReferenceMapper: (p0) => p0
              .map((e) => (
                    e.readTable<$OwnerRecipeLinesTable, OwnerRecipeLine>(table),
                    $$OwnerRecipeLinesTableReferences(db, table, e)
                  ))
              .toList(),
          prefetchHooksCallback: ({ingredientId = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [],
              addJoins: <
                  T extends TableManagerState<
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic>>(state) {
                if (ingredientId) {
                  state = state.withJoin(
                    currentTable: table,
                    currentColumn: table.ingredientId,
                    referencedTable: $$OwnerRecipeLinesTableReferences
                        ._ingredientIdTable(db),
                    referencedColumn: $$OwnerRecipeLinesTableReferences
                        ._ingredientIdTable(db)
                        .id,
                  ) as T;
                }

                return state;
              },
              getPrefetchedDataCallback: (items) async {
                return [];
              },
            );
          },
        ));
}

typedef $$OwnerRecipeLinesTableProcessedTableManager = ProcessedTableManager<
    _$AppDatabase,
    $OwnerRecipeLinesTable,
    OwnerRecipeLine,
    $$OwnerRecipeLinesTableFilterComposer,
    $$OwnerRecipeLinesTableOrderingComposer,
    $$OwnerRecipeLinesTableAnnotationComposer,
    $$OwnerRecipeLinesTableCreateCompanionBuilder,
    $$OwnerRecipeLinesTableUpdateCompanionBuilder,
    (OwnerRecipeLine, $$OwnerRecipeLinesTableReferences),
    OwnerRecipeLine,
    PrefetchHooks Function({bool ingredientId})>;

class $AppDatabaseManager {
  final _$AppDatabase _db;
  $AppDatabaseManager(this._db);
  $$PendingOrderOutboxTableTableManager get pendingOrderOutbox =>
      $$PendingOrderOutboxTableTableManager(_db, _db.pendingOrderOutbox);
  $$ServerMenuCacheTableTableManager get serverMenuCache =>
      $$ServerMenuCacheTableTableManager(_db, _db.serverMenuCache);
  $$MenuPricingEntriesTableTableManager get menuPricingEntries =>
      $$MenuPricingEntriesTableTableManager(_db, _db.menuPricingEntries);
  $$OwnerIngredientEntriesTableTableManager get ownerIngredientEntries =>
      $$OwnerIngredientEntriesTableTableManager(
          _db, _db.ownerIngredientEntries);
  $$OwnerRecipeLinesTableTableManager get ownerRecipeLines =>
      $$OwnerRecipeLinesTableTableManager(_db, _db.ownerRecipeLines);
}
