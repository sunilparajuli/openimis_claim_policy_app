import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:openimis_claim_policy_app/feature/claims/models/claim_submission_model.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart' as sqflite;

/// SQLite storage compatible with the Java Claims app claim tables.
/// [RawPayload] is an additive Flutter field used for reliable retries.
class ClaimSqliteDatabase {
  ClaimSqliteDatabase._();
  static final ClaimSqliteDatabase instance = ClaimSqliteDatabase._();

  /// Process-memory store with the same rules (demo mode and tests).
  ClaimSqliteDatabase.inMemory() {
    _useFallback = true;
  }

  static const dbName = 'openimis_claims.db';
  static const dbVersion = 3;
  static const tblClaimDetails = 'tblClaimDetails';
  static const tblClaimItems = 'tblClaimItems';
  static const tblClaimServices = 'tblClaimServices';
  static const tblClaimUploadStatus = 'tblClaimUploadStatus';

  static const statusAccepted = 'Accepted';
  static const statusRejected = 'Rejected';
  static const statusError = 'Error';
  static const statusExported = 'Exported';
  static const statusEntered = 'Entered';
  static const statusArchived = 'Archived';

  sqflite.Database? _db;
  Future<sqflite.Database?>? _opening;
  bool _useFallback = false;
  final Map<String, Map<String, dynamic>> _fallbackStore = {};

  Future<void> init() async {
    if (_db != null || _useFallback) return;
    if (_opening != null) {
      await _opening;
      return;
    }
    _opening = _open();
    await _opening;
  }

  Future<sqflite.Database?> _open() async {
    try {
      final path = p.join(await sqflite.getDatabasesPath(), dbName);
      _db = await sqflite.openDatabase(
        path,
        version: dbVersion,
        onCreate: _onCreate,
        onUpgrade: _onUpgrade,
      );
      debugPrint('[ClaimSqliteDatabase] Connected at $path');
      return _db;
    } catch (error) {
      debugPrint('[ClaimSqliteDatabase] SQLite unavailable: $error');
      _useFallback = true;
      return null;
    } finally {
      _opening = null;
    }
  }

  Future<void> _onCreate(sqflite.Database db, int version) async {
    await _createTables(db);
    await _createIndexes(db);
  }

  Future<void> _onUpgrade(
    sqflite.Database db,
    int oldVersion,
    int newVersion,
  ) async {
    if (oldVersion < 2) await _upgradeToV2(db);
    if (oldVersion < 3) await _upgradeToV3(db);
  }

  /// v3 adds the APK claim columns `Program`, `ClaimPrefix`, `TestNumber`
  /// and `Tdr`. Old rows keep loading: the columns are nullable and the
  /// retry payload remains authoritative.
  Future<void> _upgradeToV3(sqflite.Database db) async {
    final columns = await db.rawQuery('PRAGMA table_info($tblClaimDetails)');
    final names = columns.map((row) => row['name']).toSet();
    for (final column in const [
      'Program',
      'ClaimPrefix',
      'TestNumber',
      'Tdr',
    ]) {
      if (!names.contains(column)) {
        await db.execute(
          'ALTER TABLE $tblClaimDetails ADD COLUMN $column TEXT',
        );
      }
    }
  }

  Future<void> _upgradeToV2(sqflite.Database db) async {
    await db.transaction((txn) async {
      // v1 incorrectly allowed only one status. Java stores status history.
      await txn.execute(
        'ALTER TABLE $tblClaimUploadStatus RENAME TO _oldUploadStatus',
      );
      await txn.execute(_uploadStatusSql);
      await txn.execute('''
        INSERT INTO $tblClaimUploadStatus
          (ClaimUUID, UploadDate, UploadStatus, UploadMessage)
        SELECT ClaimUUID, UploadDate,
          CASE lower(UploadStatus)
            WHEN 'uploaded' THEN '$statusAccepted'
            WHEN 'accepted' THEN '$statusAccepted'
            WHEN 'rejected' THEN '$statusRejected'
            WHEN 'error' THEN '$statusError'
            ELSE '$statusError'
          END,
          UploadMessage
        FROM _oldUploadStatus
        WHERE lower(UploadStatus) != 'pending'
      ''');
      await txn.execute('DROP TABLE _oldUploadStatus');

      final columns = await txn.rawQuery(
        'PRAGMA table_info($tblClaimServices)',
      );
      final names = columns.map((row) => row['name']).toSet();
      if (!names.contains('ServicePackageType')) {
        await txn.execute(
          'ALTER TABLE $tblClaimServices ADD COLUMN ServicePackageType TEXT',
        );
      }
      if (!names.contains('SubServicesItems')) {
        await txn.execute(
          'ALTER TABLE $tblClaimServices ADD COLUMN SubServicesItems TEXT',
        );
      }
      await _createIndexes(txn);
    });
  }

  static const _uploadStatusSql =
      '''
    CREATE TABLE IF NOT EXISTS $tblClaimUploadStatus (
      ClaimUUID TEXT, UploadDate TEXT, UploadStatus TEXT, UploadMessage TEXT
    )
  ''';

  Future<void> _createTables(sqflite.DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS $tblClaimDetails (
        ClaimUUID TEXT PRIMARY KEY,
        ClaimDate TEXT, HFCode TEXT, ClaimAdmin TEXT, ClaimCode TEXT,
        GuaranteeNumber TEXT, InsureeNumber TEXT, StartDate TEXT, EndDate TEXT,
        ICDCode TEXT, Comment TEXT, Total TEXT, ICDCode1 TEXT, ICDCode2 TEXT,
        ICDCode3 TEXT, ICDCode4 TEXT, VisitType TEXT, ReferalHF TEXT,
        PatientCondition TEXT, PreAuthorization INTEGER, RawPayload TEXT,
        Program TEXT, ClaimPrefix TEXT, TestNumber TEXT, Tdr TEXT
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS $tblClaimItems (
        ClaimUUID TEXT, ItemCode TEXT, ItemPrice TEXT, ItemQuantity TEXT
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS $tblClaimServices (
        ClaimUUID TEXT, ServiceCode TEXT, ServicePrice TEXT,
        ServiceQuantity TEXT, ServicePackageType TEXT, SubServicesItems TEXT
      )
    ''');
    await db.execute(_uploadStatusSql);
  }

  Future<void> _createIndexes(sqflite.DatabaseExecutor db) async {
    await db.execute(
      'CREATE UNIQUE INDEX IF NOT EXISTS idx_claim_code ON $tblClaimDetails(ClaimCode)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_claim_items_uuid ON $tblClaimItems(ClaimUUID)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_claim_services_uuid ON $tblClaimServices(ClaimUUID)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_claim_status_uuid_date ON $tblClaimUploadStatus(ClaimUUID, UploadDate)',
    );
  }

  /// Saves a posted claim (APK `SQLHandler.saveClaim`). Pass [claimUuid]
  /// to overwrite an Entered claim opened from the listing.
  Future<String> saveClaim(
    ClaimSubmission submission, {
    String? claimUuid,
  }) async {
    await init();
    final uuid =
        claimUuid ??
        await _claimUuidForCode(submission.claimCode) ??
        _newUuid();
    final claimDate = submission.claimDate.toIso8601String().substring(0, 10);

    if (_useFallback || _db == null) {
      final previous = _fallbackStore[uuid];
      _fallbackStore[uuid] = {
        'submission': submission,
        'statuses': previous?['statuses'] ?? <String>[],
        'message': previous?['message'],
        'date': claimDate,
      };
      return uuid;
    }

    await _db!.transaction((txn) async {
      final secondary = submission.secondaryDiagnoses;
      String code(int index) =>
          index < secondary.length ? secondary[index].code : '';
      await txn.insert(tblClaimDetails, {
        'ClaimUUID': uuid,
        'ClaimDate': claimDate,
        'HFCode': submission.healthFacility,
        'ClaimAdmin': submission.claimAdmin,
        'ClaimCode': submission.claimCode,
        'GuaranteeNumber': submission.guaranteeNo ?? '',
        'InsureeNumber': submission.insureeChfId,
        'StartDate': _date(submission.startDate),
        'EndDate': _date(submission.endDate),
        'ICDCode': submission.primaryDiagnosis.code,
        'Comment': '',
        'Total': '',
        'ICDCode1': code(0),
        'ICDCode2': code(1),
        'ICDCode3': code(2),
        'ICDCode4': code(3),
        'VisitType': submission.visitType.code,
        'ReferalHF': '',
        'PatientCondition': '',
        'PreAuthorization': 0,
        'RawPayload': jsonEncode(submission.toJson()),
        'Program': submission.program?.name ?? '',
        'ClaimPrefix': submission.claimPrefix,
        'TestNumber': submission.testNumber ?? '',
        'Tdr': submission.tdr?.toString() ?? '',
      }, conflictAlgorithm: sqflite.ConflictAlgorithm.replace);
      await txn.delete(
        tblClaimItems,
        where: 'ClaimUUID = ?',
        whereArgs: [uuid],
      );
      await txn.delete(
        tblClaimServices,
        where: 'ClaimUUID = ?',
        whereArgs: [uuid],
      );
      final batch = txn.batch();
      for (final item in submission.items) {
        batch.insert(tblClaimItems, {
          'ClaimUUID': uuid,
          'ItemCode': item.item.code,
          'ItemPrice': item.price.toString(),
          'ItemQuantity': item.quantity.toString(),
        });
      }
      for (final service in submission.services) {
        batch.insert(tblClaimServices, {
          'ClaimUUID': uuid,
          'ServiceCode': service.service.code,
          'ServicePrice': service.price.toString(),
          'ServiceQuantity': service.quantity.toString(),
          'ServicePackageType': service.packageType,
          'SubServicesItems': service.packageType == 'S'
              ? null
              : jsonEncode(
                  service.packageEntries.map((e) => e.toJson()).toList(),
                ),
        });
      }
      await batch.commit(noResult: true);
    });
    return uuid;
  }

  /// Compatibility alias for callers that only append new claims.
  Future<void> saveClaimOffline(ClaimSubmission submission) async {
    await saveClaim(submission);
  }

  static String _date(DateTime value) =>
      value.toIso8601String().substring(0, 10);

  Future<String?> _claimUuidForCode(String claimCode) async {
    if (_db == null) return null;
    final rows = await _db!.query(
      tblClaimDetails,
      columns: const ['ClaimUUID'],
      where: 'ClaimCode = ?',
      whereArgs: [claimCode],
      limit: 1,
    );
    return rows.isEmpty ? null : rows.first['ClaimUUID'] as String?;
  }

  Future<List<OfflineClaimRecord>> getPendingClaims() async {
    await init();
    if (_useFallback || _db == null) {
      return _fallbackStore.entries
          .where((entry) => _fallbackTab(entry.value) == ClaimListTab.entered)
          .map((entry) => _fallbackRecord(entry.key, entry.value))
          .toList(growable: false);
    }

    // Same rule as Java SQLHandler.getAllPendingClaims: a claim remains
    // pending while it has no status except Error.
    final rows = await _db!.rawQuery('''
      SELECT d.*,
        COALESCE((SELECT s.UploadStatus FROM $tblClaimUploadStatus s
          WHERE s.ClaimUUID = d.ClaimUUID ORDER BY s.UploadDate DESC LIMIT 1),
          '$statusEntered') AS UploadStatus,
        (SELECT s.UploadMessage FROM $tblClaimUploadStatus s
          WHERE s.ClaimUUID = d.ClaimUUID ORDER BY s.UploadDate DESC LIMIT 1)
          AS UploadMessage
      FROM $tblClaimDetails d
      WHERE NOT EXISTS (
        SELECT 1 FROM $tblClaimUploadStatus s
        WHERE s.ClaimUUID = d.ClaimUUID AND s.UploadStatus != '$statusError'
      )
      ORDER BY d.ClaimDate DESC
    ''');
    return rows.map(_recordFromRow).toList(growable: false);
  }

  OfflineClaimRecord _recordFromRow(Map<String, Object?> row) {
    ClaimSubmission? submission;
    try {
      final raw = row['RawPayload'] as String?;
      if (raw != null && raw.isNotEmpty) {
        submission = ClaimSubmission.fromJson(
          jsonDecode(raw) as Map<String, dynamic>,
        );
      }
    } catch (error) {
      debugPrint('[ClaimSqliteDatabase] Invalid retry payload: $error');
    }
    return OfflineClaimRecord(
      claimUuid: row['ClaimUUID'] as String,
      claimCode: row['ClaimCode'] as String? ?? row['ClaimUUID'] as String,
      insureeChfId: row['InsureeNumber'] as String? ?? '',
      totalAmount:
          double.tryParse(row['TotalClaimed']?.toString() ?? '') ??
          double.tryParse(row['Total']?.toString() ?? '') ??
          submission?.totalAmount ??
          0,
      uploadStatus: row['UploadStatus'] as String? ?? statusEntered,
      uploadMessage: row['UploadMessage'] as String?,
      date: row['ClaimDate'] as String? ?? '',
      submission: submission,
    );
  }

  OfflineClaimRecord _fallbackRecord(String uuid, Map<String, dynamic> value) {
    final submission = value['submission'] as ClaimSubmission;
    final statuses = value['statuses'] as List<String>;
    return OfflineClaimRecord(
      claimUuid: uuid,
      claimCode: submission.claimCode,
      insureeChfId: submission.insureeChfId,
      totalAmount: submission.totalAmount,
      uploadStatus: statuses.isEmpty ? statusEntered : statuses.last,
      uploadMessage: value['message'] as String?,
      date: value['date'] as String,
      submission: submission,
    );
  }

  /// Same tab rules as the APK `SQLHandler.get*ClaimInfo` queries.
  static ClaimListTab? _fallbackTab(Map<String, dynamic> value) {
    final statuses = (value['statuses'] as List<String>).toSet();
    if (statuses.difference({statusError}).isEmpty) return ClaimListTab.entered;
    if (statuses.contains(statusArchived)) return null;
    if (statuses.contains(statusRejected)) return ClaimListTab.rejected;
    if (statuses.contains(statusAccepted) ||
        statuses.contains(statusExported)) {
      return ClaimListTab.accepted;
    }
    return null;
  }

  /// Claims of one listing tab (APK `getEnteredClaimInfo`,
  /// `getAcceptedClaimInfo`, `getRejectedClaimInfo`).
  Future<List<OfflineClaimRecord>> getClaimsForTab(ClaimListTab tab) async {
    await init();
    if (_useFallback || _db == null) {
      return _fallbackStore.entries
          .where((entry) => _fallbackTab(entry.value) == tab)
          .map((entry) => _fallbackRecord(entry.key, entry.value))
          .toList(growable: false);
    }
    final where = switch (tab) {
      ClaimListTab.entered =>
        "NOT EXISTS (SELECT 1 FROM $tblClaimUploadStatus s WHERE s.ClaimUUID = d.ClaimUUID AND s.UploadStatus != '$statusError')",
      ClaimListTab.accepted =>
        "EXISTS (SELECT 1 FROM $tblClaimUploadStatus s WHERE s.ClaimUUID = d.ClaimUUID AND (s.UploadStatus = '$statusAccepted' OR s.UploadStatus = '$statusExported')) "
            "AND NOT EXISTS (SELECT 1 FROM $tblClaimUploadStatus s WHERE s.ClaimUUID = d.ClaimUUID AND s.UploadStatus = '$statusArchived')",
      ClaimListTab.rejected =>
        "EXISTS (SELECT 1 FROM $tblClaimUploadStatus s WHERE s.ClaimUUID = d.ClaimUUID AND s.UploadStatus = '$statusRejected') "
            "AND NOT EXISTS (SELECT 1 FROM $tblClaimUploadStatus s WHERE s.ClaimUUID = d.ClaimUUID AND s.UploadStatus = '$statusArchived')",
    };
    final rows = await _db!.rawQuery('''
      SELECT d.*,
        COALESCE((SELECT s.UploadStatus FROM $tblClaimUploadStatus s
          WHERE s.ClaimUUID = d.ClaimUUID ORDER BY s.UploadDate DESC LIMIT 1),
          '$statusEntered') AS UploadStatus,
        (SELECT s.UploadMessage FROM $tblClaimUploadStatus s
          WHERE s.ClaimUUID = d.ClaimUUID ORDER BY s.UploadDate DESC LIMIT 1)
          AS UploadMessage,
        COALESCE((SELECT SUM(ItemPrice * ItemQuantity) FROM $tblClaimItems ci
          WHERE ci.ClaimUUID = d.ClaimUUID), 0) +
        COALESCE((SELECT SUM(ServicePrice * ServiceQuantity) FROM $tblClaimServices cs
          WHERE cs.ClaimUUID = d.ClaimUUID), 0) AS TotalClaimed
      FROM $tblClaimDetails d
      WHERE $where
      ORDER BY d.ClaimDate DESC
    ''');
    return rows.map(_recordFromRow).toList(growable: false);
  }

  /// One stored claim, or `null` (APK `ClaimNotFound`).
  Future<OfflineClaimRecord?> getClaim(String claimUuid) async {
    await init();
    if (_useFallback || _db == null) {
      final value = _fallbackStore[claimUuid];
      return value == null ? null : _fallbackRecord(claimUuid, value);
    }
    final rows = await _db!.rawQuery(
      '''
      SELECT d.*,
        COALESCE((SELECT s.UploadStatus FROM $tblClaimUploadStatus s
          WHERE s.ClaimUUID = d.ClaimUUID ORDER BY s.UploadDate DESC LIMIT 1),
          '$statusEntered') AS UploadStatus,
        (SELECT s.UploadMessage FROM $tblClaimUploadStatus s
          WHERE s.ClaimUUID = d.ClaimUUID ORDER BY s.UploadDate DESC LIMIT 1)
          AS UploadMessage
      FROM $tblClaimDetails d WHERE d.ClaimUUID = ?
    ''',
      [claimUuid],
    );
    return rows.isEmpty ? null : _recordFromRow(rows.first);
  }

  /// APK `SQLHandler.deleteClaim`.
  Future<void> deleteClaim(String claimUuid) async {
    await init();
    if (_useFallback || _db == null) {
      _fallbackStore.remove(claimUuid);
      return;
    }
    await _db!.transaction((txn) async {
      for (final table in const [
        tblClaimItems,
        tblClaimServices,
        tblClaimUploadStatus,
        tblClaimDetails,
      ]) {
        await txn.delete(table, where: 'ClaimUUID = ?', whereArgs: [claimUuid]);
      }
    });
  }

  /// APK `SQLHandler.getClaimCounts`: claims grouped by their latest upload
  /// status; no status or `Error` counts as `Entered`.
  Future<Map<String, int>> getClaimCounts() async {
    await init();
    final counts = <String, int>{};
    if (_useFallback || _db == null) {
      for (final value in _fallbackStore.values) {
        final statuses = value['statuses'] as List<String>;
        final latest = statuses.isEmpty ? statusEntered : statuses.last;
        final status = latest == statusError ? statusEntered : latest;
        counts[status] = (counts[status] ?? 0) + 1;
      }
      return counts;
    }
    final rows = await _db!.rawQuery(
      '''
      SELECT CASE WHEN ls IS NULL OR ls = ? THEN ? ELSE ls END AS Status,
        count(*) AS Amount
      FROM (
        SELECT (SELECT s.UploadStatus FROM $tblClaimUploadStatus s
          WHERE s.ClaimUUID = d.ClaimUUID ORDER BY s.UploadDate DESC LIMIT 1)
          AS ls
        FROM $tblClaimDetails d
      )
      GROUP BY Status
    ''',
      [statusError, statusEntered],
    );
    for (final row in rows) {
      counts[row['Status'].toString()] =
          int.tryParse(row['Amount'].toString()) ?? 0;
    }
    return counts;
  }

  /// APK "Archive Claim": adds an `Archived` status.
  Future<void> archiveClaim(String claimUuid) =>
      addUploadStatus(claimUuid, statusArchived);

  Future<void> addUploadStatus(
    String claimUuid,
    String status, {
    String? message,
  }) async {
    await init();
    if (_useFallback || _db == null) {
      final record = _fallbackStore[claimUuid];
      if (record != null) {
        (record['statuses'] as List<String>).add(status);
        record['message'] = message;
      }
      return;
    }
    await _db!.insert(tblClaimUploadStatus, {
      'ClaimUUID': claimUuid,
      'UploadDate': DateTime.now().toUtc().toIso8601String(),
      'UploadStatus': status,
      'UploadMessage': message,
    });
  }

  Future<void> markClaimUploaded(
    String claimUuid, {
    String message = 'Synced successfully',
  }) => addUploadStatus(claimUuid, statusAccepted, message: message);

  Future<void> markClaimExported(String claimUuid) => addUploadStatus(
    claimUuid,
    statusExported,
    message: 'Exported in protected XML archive',
  );

  Future<void> markClaimUploadFailed(String claimUuid, Object error) =>
      addUploadStatus(claimUuid, statusError, message: error.toString());

  Future<int> countPendingClaims() async {
    await init();
    if (_useFallback || _db == null) return (await getPendingClaims()).length;
    final result = await _db!.rawQuery('''
      SELECT COUNT(*) AS count FROM $tblClaimDetails d
      WHERE NOT EXISTS (
        SELECT 1 FROM $tblClaimUploadStatus s
        WHERE s.ClaimUUID = d.ClaimUUID AND s.UploadStatus != '$statusError'
      )
    ''');
    return sqflite.Sqflite.firstIntValue(result) ?? 0;
  }

  static String _newUuid() {
    final random = Random.secure();
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    String hex(int value) => value.toRadixString(16).padLeft(2, '0');
    final value = bytes.map(hex).join();
    return '${value.substring(0, 8)}-${value.substring(8, 12)}-'
        '${value.substring(12, 16)}-${value.substring(16, 20)}-'
        '${value.substring(20)}';
  }
}

/// Tabs of the APK claim listing (`ClaimListingPage`).
enum ClaimListTab { entered, accepted, rejected }

class OfflineClaimRecord {
  const OfflineClaimRecord({
    required this.claimUuid,
    required this.claimCode,
    required this.insureeChfId,
    required this.totalAmount,
    required this.uploadStatus,
    required this.date,
    this.uploadMessage,
    this.submission,
  });

  final String claimUuid;
  final String claimCode;
  final String insureeChfId;
  final double totalAmount;
  final String uploadStatus;
  final String? uploadMessage;
  final String date;
  final ClaimSubmission? submission;
}
