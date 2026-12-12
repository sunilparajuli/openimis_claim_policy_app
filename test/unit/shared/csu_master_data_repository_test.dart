import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openimis_claim_policy_app/data/local/csu_master_data_cache.dart';
import 'package:openimis_claim_policy_app/data/remote/api/error/api_error.dart';
import 'package:openimis_claim_policy_app/data/remote/api/service/http_service.dart';
import 'package:openimis_claim_policy_app/data/remote/graphql/native_graphql_service.dart';
import 'package:openimis_claim_policy_app/feature/shared/models/csu_master_data.dart';
import 'package:openimis_claim_policy_app/feature/shared/repositories/csu_master_data_repository.dart';

final _masterData = <String, Object?>{
  for (final key in CsuMasterData.requiredSections) key: <Object>[],
  'products': [
    {'ProdID': 1, 'ProductCode': 'CSU-UF', 'LumpSum': '1000.00'},
  ],
  'officers': [
    {'OfficerID': 201, 'Code': 'E0001'},
  ],
};

List<int> _zip(Map<String, Object?> json) {
  final content = utf8.encode(jsonEncode(json));
  final archive = Archive()
    ..addFile(ArchiveFile('MasterData.txt', content.length, content));
  return ZipEncoder().encode(archive);
}

/// GraphQL fake: returns [data] or throws [error] for `MobileMasterData`.
class _FakeGraphQL extends NativeGraphQLService {
  _FakeGraphQL(super.http, {this.data, this.error});

  final Map<String, dynamic>? data;
  final ApiError? error;
  int calls = 0;

  @override
  Future<Map<String, dynamic>> query(
    String query, {
    Map<String, dynamic>? variables,
    CancelToken? cancelToken,
    Options? options,
  }) async {
    calls++;
    expect(query, contains('MobileMasterData'));
    if (error != null) throw error!;
    return data ?? const {};
  }
}

/// HTTP fake serving only the legacy ZIP endpoint.
class _ZipHttp implements HttpService {
  _ZipHttp(this.bytes);

  final List<int>? bytes;
  int zipCalls = 0;

  @override
  Future<Response<T>> get<T>(
    String path, {
    Map<String, dynamic>? queryParameters,
    Options? options,
    CancelToken? cancelToken,
    ProgressCallback? onReceiveProgress,
  }) async {
    zipCalls++;
    expect(path, csuMasterDataEndpoint);
    return Response<T>(
      requestOptions: RequestOptions(path: path),
      statusCode: 200,
      data: bytes as T,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

void main() {
  late Directory directory;
  late CsuMasterDataCache cache;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('csu_master_data_');
    cache = CsuMasterDataCache(directoryProvider: () async => directory);
  });

  tearDown(() => directory.delete(recursive: true));

  test('decodes the APK ZIP and the GraphQL JSON to the same data', () {
    final fromZip = decodeCsuMasterDataArchive(_zip(_masterData));
    final fromJson = decodeCsuMasterDataArchive(
      utf8.encode(jsonEncode(_masterData)),
    );
    expect(fromJson, fromZip);
    expect(fromJson['products'], isA<List>());
  });

  test('uses the masterData GraphQL query without calling the ZIP', () async {
    final http = _ZipHttp(null);
    final graphql = _FakeGraphQL(http, data: {'masterData': _masterData});
    final repository = CsuMasterDataRepository(http, cache, graphql: graphql);

    final snapshot = await repository.download();

    expect(graphql.calls, 1);
    expect(http.zipCalls, 0);
    expect(snapshot.isFromCache, isFalse);
    expect(snapshot.data.products, hasLength(1));

    // The JSON is cached and reloads offline.
    final cached = await repository.loadCached();
    expect(cached?.isFromCache, isTrue);
    expect(cached?.data.products, hasLength(1));
  });

  test(
    'falls back to the ZIP when the server has no masterData query',
    () async {
      final http = _ZipHttp(_zip(_masterData));
      final graphql = _FakeGraphQL(
        http,
        error: const ApiError(
          type: ApiErrorType.client,
          message: 'Cannot query field "masterData" on type "Query".',
        ),
      );
      final repository = CsuMasterDataRepository(http, cache, graphql: graphql);

      final snapshot = await repository.download();

      expect(graphql.calls, 1);
      expect(http.zipCalls, 1);
      expect(snapshot.data.products, hasLength(1));
      expect(Uint8List.fromList((await cache.read())!).sublist(0, 2), [
        0x50,
        0x4B,
      ]);
    },
  );

  test('does not fall back when the device is offline', () async {
    final http = _ZipHttp(_zip(_masterData));
    final graphql = _FakeGraphQL(
      http,
      error: const ApiError(type: ApiErrorType.network, message: 'offline'),
    );
    final repository = CsuMasterDataRepository(http, cache, graphql: graphql);

    await expectLater(repository.download(), throwsA(isA<ApiError>()));
    expect(http.zipCalls, 0);
  });

  test('reads a large cheque table compactly (CSU server size)', () {
    const rows = 400000;
    final json = <String, Object?>{
      ..._masterData,
      'cheques': [
        for (var i = 0; i < rows; i++)
          {
            'idChequeImportLine': i,
            'chequeImportLineCode': 'CS${i.toString().padLeft(9, '0')}',
            'chequeImportLineDate': '2026-01-01',
            'chequeImportLineStatus': i.isEven ? 'New' : 'Used',
          },
      ],
    };
    final watch = Stopwatch()..start();
    final decoded = decodeCsuMasterDataArchive(_zip(json));
    final data = CsuMasterData.fromJson(decoded);
    watch.stop();

    expect(data.chequeCount, rows);
    expect(data.chequeStatus('CS000000000'), 'New');
    expect(data.chequeStatus('CS000000001'), 'Used');
    expect(data.chequeStatus('missing'), '');
    // Other sections are untouched; the rows themselves are not kept.
    expect(data.products, hasLength(1));
    expect(data.records('cheques'), isEmpty);
    expect(watch.elapsed, lessThan(const Duration(seconds: 30)));
  });

  test('small documents keep cheque lookup from the rows', () {
    final data = CsuMasterData.fromJson({
      ..._masterData,
      'cheques': [
        {'chequeImportLineCode': 'A"]1', 'chequeImportLineStatus': 'cancel'},
      ],
    });
    expect(data.chequeStatus('A"]1'), 'cancel');

    final decoded = CsuMasterData.fromJson(
      decodeCsuMasterDataArchive(
        utf8.encode(
          jsonEncode({
            ..._masterData,
            'cheques': [
              {
                'chequeImportLineCode': 'A"]1',
                'chequeImportLineStatus': 'cancel',
              },
            ],
          }),
        ),
      ),
    );
    expect(decoded.chequeStatus('A"]1'), 'cancel');
    expect(decoded.products, hasLength(1));
  });
}
