import 'package:openimis_claim_policy_app/data/remote/api/api_endpoints.dart';
import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:openimis_claim_policy_app/data/local/csu_master_data_cache.dart';
import 'package:openimis_claim_policy_app/data/remote/api/error/api_error.dart';
import 'package:openimis_claim_policy_app/data/remote/api/service/http_service.dart';
import 'package:openimis_claim_policy_app/data/remote/graphql/native_graphql_service.dart';
import 'package:openimis_claim_policy_app/feature/shared/data/remote/master_data_queries.dart';
import 'package:openimis_claim_policy_app/feature/shared/models/csu_master_data.dart';

const csuMasterDataEndpoint = ApiEndpoints.masterData;

class CsuMasterDataRepository {
  CsuMasterDataRepository(
    this._http,
    this._cache, {
    NativeGraphQLService? graphql,
  }) : _graphql = graphql ?? NativeGraphQLService(_http);

  final HttpService _http;
  final CsuMasterDataCache _cache;
  final NativeGraphQLService _graphql;

  Future<CsuMasterDataSnapshot?> loadCached() async {
    final bytes = await _cache.read();
    if (bytes == null) return null;
    final json = await compute(decodeCsuMasterDataArchive, bytes);
    return CsuMasterDataSnapshot(
      data: CsuMasterData.fromJson(json),
      synchronizedAt: await _cache.lastSynchronizedAt(),
      isFromCache: true,
    );
  }

  /// Downloads master data: first as JSON through the `masterData` GraphQL
  /// query, then, if the server does not offer it, as the APK's ZIP.
  Future<CsuMasterDataSnapshot> download({
    ProgressCallback? onReceiveProgress,
  }) async {
    final bytes =
        await _downloadAsJson() ??
        await _downloadZip(onReceiveProgress: onReceiveProgress);

    // Decode and parse off the UI isolate; large catalogs must not block entry.
    final json = await compute(decodeCsuMasterDataArchive, bytes);
    final masterData = CsuMasterData.fromJson(json);
    await _cache.write(bytes);
    return CsuMasterDataSnapshot(
      data: masterData,
      synchronizedAt: await _cache.lastSynchronizedAt(),
      isFromCache: false,
    );
  }

  /// UTF-8 JSON bytes from `masterData`, or `null` when the server does not
  /// have the query (or refuses it), so the ZIP endpoint is tried instead.
  Future<List<int>?> _downloadAsJson() async {
    try {
      final data = await _graphql.query(MasterDataQueries.masterData);
      final masterData = data['masterData'];
      if (masterData is! Map) return null;
      return utf8.encode(jsonEncode(masterData));
    } on ApiError catch (error) {
      if (error.type == ApiErrorType.network ||
          error.type == ApiErrorType.timeout ||
          error.type == ApiErrorType.unauthorized) {
        rethrow;
      }
      return null;
    }
  }

  Future<List<int>> _downloadZip({ProgressCallback? onReceiveProgress}) async {
    final response = await _http.get<List<int>>(
      csuMasterDataEndpoint,
      options: Options(
        responseType: ResponseType.bytes,
        // The APK (FetchMasterData) sends no Accept header. openIMIS answers
        // `Accept: application/zip` with 406 Not Acceptable, so accept any.
        headers: const {'Accept': '*/*'},
      ),
      onReceiveProgress: onReceiveProgress,
    );
    final bytes = response.data;
    if (bytes == null || bytes.isEmpty) {
      throw const FormatException('The master-data archive is empty.');
    }
    return bytes;
  }
}

class CsuMasterDataSnapshot {
  const CsuMasterDataSnapshot({
    required this.data,
    required this.synchronizedAt,
    required this.isFromCache,
  });

  final CsuMasterData data;
  final DateTime? synchronizedAt;
  final bool isFromCache;
}

/// Isolate entry point: decodes cached or downloaded master data, either the
/// APK ZIP (`PK` signature) or the plain JSON from the `masterData` query.
Map<String, dynamic> decodeCsuMasterDataArchive(List<int> bytes) {
  final isZip = bytes.length >= 2 && bytes[0] == 0x50 && bytes[1] == 0x4B;
  if (!isZip) return _decodeMasterDataJson(bytes);

  final archive = ZipDecoder().decodeBytes(
    Uint8List.fromList(bytes),
    verify: true,
    throwOnError: true,
  );

  ArchiveFile? masterDataFile;
  for (final entry in archive) {
    final leafName = entry.name.split('/').last.toLowerCase();
    if (entry.isFile && leafName == 'masterdata.txt') {
      masterDataFile = entry;
      break;
    }
  }
  if (masterDataFile == null) {
    throw const FormatException('The ZIP does not contain MasterData.txt.');
  }
  // The CSU test server sends ~120 MB, almost all of it the full Chèque
  // Santé table; that section is read compactly below.
  if (masterDataFile.size > maxMasterDataBytes) {
    throw FormatException(
      'MasterData.txt is ${masterDataFile.size ~/ (1024 * 1024)} MB; '
      'the limit is ${maxMasterDataBytes ~/ (1024 * 1024)} MB.',
    );
  }

  final content = masterDataFile.readBytes();
  if (content == null || content.isEmpty) {
    throw const FormatException('MasterData.txt is empty.');
  }
  return _decodeMasterDataJson(content);
}

/// Largest `MasterData.txt` accepted.
const maxMasterDataBytes = 512 * 1024 * 1024;

/// Key under which [decodeCsuMasterDataArchive] returns the cheque
/// code -> status table built from the `cheques` section.
const chequeStatusesKey = '_chequeStatuses';

Map<String, dynamic> _decodeMasterDataJson(List<int> content) {
  var text = utf8.decode(content);
  final cheques = _extractChequeStatuses(text);
  if (cheques != null) {
    text =
        '${text.substring(0, cheques.start)}[]${text.substring(cheques.end)}';
  }
  final decoded = jsonDecode(text);
  if (decoded is! Map) {
    throw const FormatException('MasterData.txt must contain a JSON object.');
  }
  return {
    for (final entry in decoded.entries) entry.key.toString(): entry.value,
    if (cheques != null) chequeStatusesKey: cheques.statuses,
  };
}

/// The `cheques` array can hold hundreds of thousands of rows. Decoding each
/// row into a map would exhaust phone memory, and only a cheque's status is
/// ever needed (APK `getChequeStatut`), so the array is scanned as text into
/// a code -> status table and replaced by `[]` before the JSON is decoded.
({int start, int end, Map<String, String> statuses})? _extractChequeStatuses(
  String text,
) {
  final key = RegExp(r'"cheques"\s*:\s*\[').firstMatch(text);
  if (key == null) return null;
  final start = key.end - 1; // the '['
  var end = -1;
  var inString = false;
  for (var i = start + 1; i < text.length; i++) {
    final char = text.codeUnitAt(i);
    if (inString) {
      if (char == 0x5C) {
        i++; // skip escaped character
      } else if (char == 0x22) {
        inString = false;
      }
    } else if (char == 0x22) {
      inString = true;
    } else if (char == 0x5D) {
      end = i + 1; // past the ']'
      break;
    }
  }
  if (end < 0) {
    throw const FormatException('The cheques section is not closed.');
  }

  final statuses = <String, String>{};
  final interned = <String, String>{};
  final row = RegExp(r'\{[^{}]*\}');
  for (final match in row.allMatches(text, start)) {
    if (match.start >= end) break;
    final fields = jsonDecode(match.group(0)!) as Map;
    final code = fields['chequeImportLineCode'] ?? fields['code'];
    if (code == null) continue;
    final status =
        (fields['chequeImportLineStatus'] ?? fields['status'])?.toString() ??
        '';
    statuses[code.toString()] = interned.putIfAbsent(status, () => status);
  }
  return (start: start, end: end, statuses: statuses);
}
