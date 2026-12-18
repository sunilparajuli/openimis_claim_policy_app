import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:openimis_claim_policy_app/feature/policies/data/offline/insuree_photo_store.dart';
import 'package:openimis_claim_policy_app/feature/policies/models/offline_policy_enrollment.dart';
import 'package:openimis_claim_policy_app/feature/policies/models/offline_insuree_update.dart';
import 'package:openimis_claim_policy_app/feature/policies/models/policy_enrollment.dart';
import 'package:openimis_claim_policy_app/feature/policies/models/policy_renewal.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart' as sqflite;

class PolicyEnrollmentDatabase {
  PolicyEnrollmentDatabase._(this.photos);

  /// Test constructor with its own photo store (and in-memory fallback when
  /// SQLite is unavailable).
  @visibleForTesting
  PolicyEnrollmentDatabase.withPhotoStore(this.photos);

  static final instance = PolicyEnrollmentDatabase._(
    InsureePhotoStore.instance,
  );

  final InsureePhotoStore photos;
  static const _databaseName = 'openimis_policy_enrolments.db';
  static const _table = 'offline_policy_enrolments';
  static const _updateTable = 'offline_insuree_updates';
  static const _renewalTable = 'offline_policy_renewals';
  static const statusEntered = 'Entered';
  static const statusError = 'Error';
  static const statusSynced = 'Synced';

  sqflite.Database? _database;
  Future<sqflite.Database?>? _opening;
  bool _useFallback = false;
  final Map<String, PolicyEnrollmentRecord> _fallback = {};
  final Map<String, InsureeUpdateRecord> _fallbackUpdates = {};
  final Map<String, PolicyRenewalRecord> _fallbackRenewals = {};

  Future<void> init() async {
    if (_database != null || _useFallback) return;
    _opening ??= _open();
    await _opening;
  }

  Future<sqflite.Database?> _open() async {
    try {
      final path = p.join(await sqflite.getDatabasesPath(), _databaseName);
      _database = await sqflite.openDatabase(
        path,
        version: 3,
        onCreate: (database, _) async {
          await database.execute('''
          CREATE TABLE $_table (
            EnrollmentId TEXT PRIMARY KEY,
            Application TEXT NOT NULL,
            HeadChfId TEXT NOT NULL,
            CreatedAt TEXT NOT NULL,
            UpdatedAt TEXT NOT NULL,
            SyncStatus TEXT NOT NULL,
            ErrorMessage TEXT,
            Payload TEXT NOT NULL
          )
        ''');
          await _createUpdateTable(database);
          await _createRenewalTable(database);
        },
        onUpgrade: (database, oldVersion, _) async {
          if (oldVersion < 2) await _createUpdateTable(database);
          if (oldVersion < 3) await _createRenewalTable(database);
        },
      );
      return _database;
    } catch (error) {
      debugPrint('[PolicyEnrollmentDatabase] SQLite unavailable: $error');
      _useFallback = true;
      return null;
    } finally {
      _opening = null;
    }
  }

  Future<void> save(OfflinePolicyEnrollment enrollment) async {
    await init();
    enrollment = await _externalizePhotos(enrollment);
    final record = PolicyEnrollmentRecord(
      enrollment: enrollment,
      status: statusEntered,
    );
    if (_useFallback || _database == null) {
      _fallback[enrollment.id] = record;
      return;
    }
    final now = DateTime.now().toUtc().toIso8601String();
    await _database!.insert(_table, {
      'EnrollmentId': enrollment.id,
      'Application': enrollment.family.application.name,
      'HeadChfId': enrollment.family.head.chfId,
      'CreatedAt': enrollment.createdAt.toUtc().toIso8601String(),
      'UpdatedAt': now,
      'SyncStatus': statusEntered,
      'ErrorMessage': null,
      'Payload': jsonEncode(enrollment.toJson()),
    }, conflictAlgorithm: sqflite.ConflictAlgorithm.replace);
  }

  Future<List<PolicyEnrollmentRecord>> pending() async {
    await init();
    if (_useFallback || _database == null) {
      return _fallback.values
          .where((record) => record.status != statusSynced)
          .toList(growable: false);
    }
    // Read IDs first, then each row on its own, so one unreadable row (for
    // example a pre-v2 payload above Android's 2 MB cursor limit) does not
    // hide the rest of the queue.
    final ids = await _database!.query(
      _table,
      columns: ['EnrollmentId'],
      where: 'SyncStatus != ?',
      whereArgs: [statusSynced],
      orderBy: 'CreatedAt ASC',
    );
    final records = <PolicyEnrollmentRecord>[];
    for (final idRow in ids) {
      final id = idRow['EnrollmentId'] as String;
      try {
        final rows = await _database!.query(
          _table,
          where: 'EnrollmentId = ?',
          whereArgs: [id],
          limit: 1,
        );
        if (rows.isEmpty) continue;
        records.add(await _migrate(rows.single));
      } catch (error) {
        debugPrint('[PolicyEnrollmentDatabase] skipped unreadable $id: $error');
      }
    }
    return records;
  }

  /// Upgrades a stored row to [OfflinePolicyEnrollment.currentSchemaVersion].
  ///
  /// * v1 -> v2: inline base64 photos move to files.
  /// * v2 -> v3: fields added for APK parity (premiums, location cascade,
  ///   optional insuree identity) default when absent; the row is rewritten
  ///   in the v3 shape.
  Future<PolicyEnrollmentRecord> _migrate(Map<String, Object?> row) async {
    final json = Map<String, dynamic>.from(
      jsonDecode(row['Payload'] as String) as Map,
    );
    final version = OfflinePolicyEnrollment.schemaVersionOf(json);
    final record = _recordFrom(row, json);
    if (version >= OfflinePolicyEnrollment.currentSchemaVersion) {
      return record;
    }
    var migrated = record.enrollment;
    if (version < 2) migrated = await _externalizePhotos(migrated);
    // v2 -> v3 needs no data change beyond the defaults applied by fromJson.
    await _database!.update(
      _table,
      {'Payload': jsonEncode(migrated.toJson())},
      where: 'EnrollmentId = ?',
      whereArgs: [migrated.id],
    );
    return PolicyEnrollmentRecord(
      enrollment: migrated,
      status: record.status,
      error: record.error,
    );
  }

  /// Migrates a stored payload map without a database (tests, fallback).
  @visibleForTesting
  static Map<String, dynamic> migratePayload(Map<String, dynamic> json) =>
      OfflinePolicyEnrollment.fromJson(json).toJson();

  Future<OfflinePolicyEnrollment> _externalizePhotos(
    OfflinePolicyEnrollment enrollment,
  ) async {
    final head = await photos.externalize(
      enrollment.id,
      'head',
      enrollment.family.head,
    );
    final members = [
      for (final member in enrollment.members)
        await photos.externalize(
          enrollment.id,
          'member-${member.chfId}',
          member,
        ),
    ];
    return enrollment.copyWith(
      family: enrollment.family.withHead(head),
      members: List.unmodifiable(members),
    );
  }

  Future<OfflinePolicyEnrollment> addMember(
    String enrollmentId,
    PolicyInsureeDraft member,
  ) async {
    await init();
    member = await photos.externalize(
      enrollmentId,
      'member-${member.chfId}',
      member,
    );
    if (_useFallback || _database == null) {
      final current = _fallback[enrollmentId];
      if (current == null || current.status == statusSynced) {
        throw const FormatException('Pending family enrolment not found.');
      }
      final updated = current.enrollment.withMember(member);
      _fallback[enrollmentId] = PolicyEnrollmentRecord(
        enrollment: updated,
        status: statusEntered,
      );
      return updated;
    }
    final rows = await _database!.query(
      _table,
      where: 'EnrollmentId = ? AND SyncStatus != ?',
      whereArgs: [enrollmentId, statusSynced],
      limit: 1,
    );
    if (rows.isEmpty) {
      throw const FormatException('Pending family enrolment not found.');
    }
    final updated = (await _migrate(rows.single)).enrollment.withMember(member);
    await _database!.update(
      _table,
      {
        'Payload': jsonEncode(updated.toJson()),
        'SyncStatus': statusEntered,
        'ErrorMessage': null,
        'UpdatedAt': DateTime.now().toUtc().toIso8601String(),
      },
      where: 'EnrollmentId = ?',
      whereArgs: [enrollmentId],
    );
    return updated;
  }

  Future<void> markSynced(String id) => _setStatus(id, statusSynced);

  /// Removes a local family and its photo files (APK `DeleteFamily`).
  Future<void> delete(String id) async {
    await init();
    if (_useFallback || _database == null) {
      _fallback.remove(id);
    } else {
      await _database!.delete(
        _table,
        where: 'EnrollmentId = ?',
        whereArgs: [id],
      );
    }
    await photos.deleteEnrollment(id);
  }

  Future<void> saveRenewal(OfflinePolicyRenewal renewal) async {
    await init();
    final record = PolicyRenewalRecord(renewal: renewal, status: statusEntered);
    if (_useFallback || _database == null) {
      _fallbackRenewals[renewal.id] = record;
      return;
    }
    final now = DateTime.now().toUtc().toIso8601String();
    await _database!.insert(_renewalTable, {
      'RenewalKey': renewal.id,
      'RenewalId': renewal.renewalId,
      'CreatedAt': renewal.createdAt.toUtc().toIso8601String(),
      'UpdatedAt': now,
      'SyncStatus': statusEntered,
      'ErrorMessage': null,
      'Payload': jsonEncode(renewal.toJson()),
    }, conflictAlgorithm: sqflite.ConflictAlgorithm.replace);
  }

  Future<List<PolicyRenewalRecord>> pendingRenewals() async {
    await init();
    if (_useFallback || _database == null) {
      return _fallbackRenewals.values
          .where((record) => record.status != statusSynced)
          .toList(growable: false);
    }
    final rows = await _database!.query(
      _renewalTable,
      where: 'SyncStatus != ?',
      whereArgs: [statusSynced],
      orderBy: 'CreatedAt ASC',
    );
    return rows
        .map(
          (row) => PolicyRenewalRecord(
            renewal: OfflinePolicyRenewal.fromJson(
              Map<String, dynamic>.from(
                jsonDecode(row['Payload'] as String) as Map,
              ),
            ),
            status: row['SyncStatus'] as String,
            error: row['ErrorMessage'] as String?,
          ),
        )
        .toList(growable: false);
  }

  /// Renewal IDs already handled on this device (APK `isDone = 'Y'`).
  Future<Set<int>> handledRenewalIds() async {
    await init();
    if (_useFallback || _database == null) {
      return _fallbackRenewals.values
          .map((record) => record.renewal.renewalId)
          .toSet();
    }
    final rows = await _database!.query(_renewalTable, columns: ['RenewalId']);
    return rows
        .map((row) => int.tryParse(row['RenewalId']?.toString() ?? ''))
        .whereType<int>()
        .toSet();
  }

  /// Removes a renewal saved on the device before it is sent. A listed
  /// renewal then shows in the server list again.
  Future<void> deleteRenewal(String id) async {
    await init();
    if (_useFallback || _database == null) {
      _fallbackRenewals.remove(id);
      return;
    }
    await _database!.delete(
      _renewalTable,
      where: 'RenewalKey = ?',
      whereArgs: [id],
    );
  }

  Future<void> markRenewalSynced(String id) =>
      _setRenewalStatus(id, statusSynced);

  Future<void> markRenewalFailed(String id, Object error) =>
      _setRenewalStatus(id, statusError, error: error.toString());

  Future<void> _setRenewalStatus(
    String id,
    String status, {
    String? error,
  }) async {
    await init();
    if (_useFallback || _database == null) {
      final current = _fallbackRenewals[id];
      if (current != null) {
        _fallbackRenewals[id] = PolicyRenewalRecord(
          renewal: current.renewal,
          status: status,
          error: error,
        );
      }
      return;
    }
    await _database!.update(
      _renewalTable,
      {
        'SyncStatus': status,
        'ErrorMessage': error,
        'UpdatedAt': DateTime.now().toUtc().toIso8601String(),
      },
      where: 'RenewalKey = ?',
      whereArgs: [id],
    );
  }

  Future<void> markFailed(String id, Object error) =>
      _setStatus(id, statusError, error: error.toString());

  Future<void> saveInsureeUpdate(OfflineInsureeUpdate update) async {
    await init();
    final record = InsureeUpdateRecord(update: update, status: statusEntered);
    if (_useFallback || _database == null) {
      _fallbackUpdates[update.id] = record;
      return;
    }
    final now = DateTime.now().toUtc().toIso8601String();
    await _database!.insert(_updateTable, {
      'UpdateId': update.id,
      'Application': update.application.name,
      'ChfId': update.insuree.chfId,
      'CreatedAt': update.createdAt.toUtc().toIso8601String(),
      'UpdatedAt': now,
      'SyncStatus': statusEntered,
      'ErrorMessage': null,
      'Payload': jsonEncode(update.toJson()),
    }, conflictAlgorithm: sqflite.ConflictAlgorithm.replace);
  }

  Future<List<InsureeUpdateRecord>> pendingInsureeUpdates() async {
    await init();
    if (_useFallback || _database == null) {
      return _fallbackUpdates.values
          .where((record) => record.status != statusSynced)
          .toList(growable: false);
    }
    final rows = await _database!.query(
      _updateTable,
      where: 'SyncStatus != ?',
      whereArgs: [statusSynced],
      orderBy: 'CreatedAt ASC',
    );
    return rows
        .map(
          (row) => InsureeUpdateRecord(
            update: OfflineInsureeUpdate.fromJson(
              Map<String, dynamic>.from(
                jsonDecode(row['Payload'] as String) as Map,
              ),
            ),
            status: row['SyncStatus'] as String,
            error: row['ErrorMessage'] as String?,
          ),
        )
        .toList(growable: false);
  }

  Future<void> markInsureeUpdateSynced(String id) =>
      _setUpdateStatus(id, statusSynced);

  Future<void> markInsureeUpdateFailed(String id, Object error) =>
      _setUpdateStatus(id, statusError, error: error.toString());

  Future<void> _setStatus(String id, String status, {String? error}) async {
    await init();
    if (_useFallback || _database == null) {
      final current = _fallback[id];
      if (current != null) {
        _fallback[id] = PolicyEnrollmentRecord(
          enrollment: current.enrollment,
          status: status,
          error: error,
        );
      }
      return;
    }
    await _database!.update(
      _table,
      {
        'SyncStatus': status,
        'ErrorMessage': error,
        'UpdatedAt': DateTime.now().toUtc().toIso8601String(),
      },
      where: 'EnrollmentId = ?',
      whereArgs: [id],
    );
  }

  Future<void> _setUpdateStatus(
    String id,
    String status, {
    String? error,
  }) async {
    await init();
    if (_useFallback || _database == null) {
      final current = _fallbackUpdates[id];
      if (current != null) {
        _fallbackUpdates[id] = InsureeUpdateRecord(
          update: current.update,
          status: status,
          error: error,
        );
      }
      return;
    }
    await _database!.update(
      _updateTable,
      {
        'SyncStatus': status,
        'ErrorMessage': error,
        'UpdatedAt': DateTime.now().toUtc().toIso8601String(),
      },
      where: 'UpdateId = ?',
      whereArgs: [id],
    );
  }

  static Future<void> _createUpdateTable(sqflite.DatabaseExecutor database) =>
      database.execute('''
    CREATE TABLE IF NOT EXISTS $_updateTable (
      UpdateId TEXT PRIMARY KEY,
      Application TEXT NOT NULL,
      ChfId TEXT NOT NULL,
      CreatedAt TEXT NOT NULL,
      UpdatedAt TEXT NOT NULL,
      SyncStatus TEXT NOT NULL,
      ErrorMessage TEXT,
      Payload TEXT NOT NULL
    )
  ''');

  static Future<void> _createRenewalTable(sqflite.DatabaseExecutor database) =>
      database.execute('''
    CREATE TABLE IF NOT EXISTS $_renewalTable (
      RenewalKey TEXT PRIMARY KEY,
      RenewalId INTEGER NOT NULL,
      CreatedAt TEXT NOT NULL,
      UpdatedAt TEXT NOT NULL,
      SyncStatus TEXT NOT NULL,
      ErrorMessage TEXT,
      Payload TEXT NOT NULL
    )
  ''');

  static PolicyEnrollmentRecord _recordFrom(
    Map<String, Object?> row,
    Map<String, dynamic> json,
  ) => PolicyEnrollmentRecord(
    enrollment: OfflinePolicyEnrollment.fromJson(json),
    status: row['SyncStatus']?.toString() ?? statusEntered,
    error: row['ErrorMessage']?.toString(),
  );
}

class PolicyEnrollmentRecord {
  const PolicyEnrollmentRecord({
    required this.enrollment,
    required this.status,
    this.error,
  });

  final OfflinePolicyEnrollment enrollment;
  final String status;
  final String? error;
}

class InsureeUpdateRecord {
  const InsureeUpdateRecord({
    required this.update,
    required this.status,
    this.error,
  });

  final OfflineInsureeUpdate update;
  final String status;
  final String? error;
}

class PolicyRenewalRecord {
  const PolicyRenewalRecord({
    required this.renewal,
    required this.status,
    this.error,
  });

  final OfflinePolicyRenewal renewal;
  final String status;
  final String? error;
}
