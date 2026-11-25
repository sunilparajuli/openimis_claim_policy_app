import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:openimis_claim_policy_app/data/remote/json_read.dart';
import 'package:openimis_claim_policy_app/feature/insuree/models/insuree_model.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart' as sqflite;

final insureeEnquiryCacheProvider = Provider<InsureeEnquiryCache>(
  (ref) => InsureeEnquiryCache.instance,
);

/// Offline enquiry data in the APK `tblPolicyInquiry` shape: one row per
/// policy with the insuree columns repeated. The APKs read this table when
/// the device is offline; Flutter fills it from successful online enquiries.
///
/// Like the APK table it keeps no balances (`TotalVisitsLeft`, ...).
class InsureeEnquiryCache {
  InsureeEnquiryCache._();

  /// Separate instance for tests; never opens SQLite.
  @visibleForTesting
  InsureeEnquiryCache.memory() : _useFallback = true;

  static final instance = InsureeEnquiryCache._();

  static const _databaseName = 'openimis_enquiry.db';
  static const table = 'tblPolicyInquiry';
  static const _columns = [
    'CHFID',
    'Photo',
    'InsureeName',
    'DOB',
    'Gender',
    'ProductCode',
    'ProductName',
    'ExpiryDate',
    'Status',
    'DedType',
    'Ded1',
    'Ded2',
    'Ceiling1',
    'Ceiling2',
  ];

  sqflite.Database? _database;
  Future<void>? _opening;
  bool _useFallback = false;
  final Map<String, List<Map<String, Object?>>> _fallback = {};

  Future<void> _init() async {
    if (_database != null || _useFallback) return;
    return _opening ??= _open();
  }

  Future<void> _open() async {
    try {
      _database = await sqflite.openDatabase(
        p.join(await sqflite.getDatabasesPath(), _databaseName),
        version: 1,
        onCreate: (db, _) => db.execute('''
          CREATE TABLE $table (
            CHFID TEXT, Photo BLOB, InsureeName TEXT, DOB TEXT, Gender TEXT,
            ProductCode TEXT, ProductName TEXT, ExpiryDate TEXT, Status TEXT,
            DedType REAL, Ded1 REAL, Ded2 REAL, Ceiling1 REAL, Ceiling2 REAL
          )'''),
      );
    } catch (error) {
      debugPrint('[InsureeEnquiryCache] SQLite unavailable: $error');
      _useFallback = true;
    } finally {
      _opening = null;
    }
  }

  /// Replaces the rows of [insuree] with its latest online enquiry.
  Future<void> save(Insuree insuree) async {
    final chfId = insuree.chfId.trim();
    if (chfId.isEmpty) return;
    final rows = rowsFor(insuree);
    await _init();
    final database = _database;
    if (_useFallback || database == null) {
      _fallback[chfId] = rows;
      return;
    }
    await database.transaction((txn) async {
      await txn.delete(table, where: 'Trim(CHFID) = ?', whereArgs: [chfId]);
      for (final row in rows) {
        await txn.insert(table, row);
      }
    });
  }

  /// APK `getDataFromDb`: `SELECT ... FROM tblPolicyInquiry WHERE
  /// Trim(CHFID) = ?`. Null when nothing is stored for [chfId].
  Future<Insuree?> find(String chfId) async {
    final key = chfId.trim();
    await _init();
    final database = _database;
    final rows = _useFallback || database == null
        ? _fallback[key] ?? const <Map<String, Object?>>[]
        : await database.query(
            table,
            columns: _columns,
            where: 'Trim(CHFID) = ?',
            whereArgs: [key],
          );
    return fromRows(key, rows);
  }

  @visibleForTesting
  static List<Map<String, Object?>> rowsFor(Insuree insuree) {
    Map<String, Object?> row(InsureePolicy? policy) => {
      'CHFID': insuree.chfId.trim(),
      'Photo': insuree.photoBytes,
      'InsureeName': insuree.fullName,
      'DOB': insuree.dob,
      'Gender': insuree.gender,
      'ProductCode': policy?.code,
      'ProductName': policy?.name,
      'ExpiryDate': policy?.expiryDate,
      'Status': policy?.status,
      'DedType': policy?.deductibleType,
      'Ded1': policy?.deductibleIp,
      'Ded2': policy?.deductibleOp,
      'Ceiling1': policy?.ceilingIp,
      'Ceiling2': policy?.ceilingOp,
    };
    // An insuree without policy keeps one row so it is still found offline.
    return insuree.policies.isEmpty
        ? [row(null)]
        : insuree.policies.map(row).toList(growable: false);
  }

  @visibleForTesting
  static Insuree? fromRows(String chfId, List<Map<String, Object?>> rows) {
    if (rows.isEmpty) return null;
    final first = rows.first;
    final name = jsonString(first['InsureeName']);
    if (name == null) return null;
    final photo = first['Photo'];
    return Insuree(
      chfId: chfId,
      fullName: name,
      dob: jsonString(first['DOB']),
      gender: jsonString(first['Gender']),
      photoBytes: photo is Uint8List
          ? photo
          : photo is List<int>
          ? Uint8List.fromList(photo)
          : null,
      policies: [
        for (final row in rows)
          if (row['ProductCode'] != null || row['ExpiryDate'] != null)
            InsureePolicy(
              code: jsonString(row['ProductCode']) ?? '',
              name: jsonString(row['ProductName']) ?? '',
              expiryDate: jsonString(row['ExpiryDate']),
              status: jsonString(row['Status']) ?? InsureePolicyStatus.expired,
              deductibleType: jsonDouble(row['DedType']),
              deductibleIp: jsonDouble(row['Ded1']),
              deductibleOp: jsonDouble(row['Ded2']),
              ceilingIp: jsonDouble(row['Ceiling1']),
              ceilingOp: jsonDouble(row['Ceiling2']),
            ),
      ],
    );
  }
}
