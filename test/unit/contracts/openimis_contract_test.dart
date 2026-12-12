import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openimis_claim_policy_app/data/remote/api/api_endpoints.dart';
import 'package:openimis_claim_policy_app/data/remote/api/service/dio_http_service.dart';
import 'package:openimis_claim_policy_app/data/remote/graphql/native_graphql_service.dart';
import 'package:openimis_claim_policy_app/feature/login/models/login_request_model.dart';
import 'package:openimis_claim_policy_app/feature/login/repositories/openimis_auth_repository.dart';
import 'package:openimis_claim_policy_app/feature/policies/repositories/report_repository.dart';

/// Contract tests: each server response fixture in test/fixtures/openimis is
/// fed through the real repository (query -> HTTP -> DTO -> app model).
/// A failing test after a backend change points at the DTO to update.
Map<String, dynamic> fixture(String name) =>
    jsonDecode(File('test/fixtures/openimis/$name.json').readAsStringSync())
        as Map<String, dynamic>;

class FixtureServer extends Interceptor {
  FixtureServer(this.byOperation);

  /// GraphQL operation name (or REST path) -> fixture name.
  final Map<String, String> byOperation;
  final requests = <RequestOptions>[];

  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    requests.add(options);
    final body = options.data is Map ? options.data as Map : const {};
    final document = body['query']?.toString() ?? '';
    for (final entry in byOperation.entries) {
      if (document.contains(entry.key) || options.path == entry.key) {
        final data = fixture(entry.value);
        return handler.resolve(
          Response(
            requestOptions: options,
            statusCode: 200,
            data: document.isEmpty ? data : {'data': data},
          ),
        );
      }
    }
    handler.reject(
      DioException(requestOptions: options, error: 'No fixture for request'),
    );
  }
}

void main() {
  late Dio dio;
  late DioHttpService http;
  late NativeGraphQLService graphql;

  FixtureServer serve(Map<String, String> routes) {
    final server = FixtureServer(routes);
    dio.interceptors.add(server);
    return server;
  }

  setUp(() {
    dio = Dio(BaseOptions(baseUrl: 'https://example.invalid/'));
    http = DioHttpService(dio);
    graphql = NativeGraphQLService(http);
  });
  tearDown(() => dio.close());

  test('login reads token and expiry', () async {
    final server = serve({ApiEndpoints.login: 'login'});
    final result = await OpenImisAuthRepository(
      http,
    ).login(LoginRequestModel(userName: ' admin ', password: 'secret'));
    expect(result.token, startsWith('eyJ'));
    expect(result.expiresOn, 1798761600);
    expect(server.requests.single.data, {
      'username': 'admin',
      'password': 'secret',
    });
  });

  test('snapshot indicators accept numeric-string counts', () async {
    serve({'GetSnapshotPolicies': 'indicators_snapshot'});
    final counts = await ReportRepository(
      graphql,
      http,
    ).indicators('OFF-1', DateTime(2026));
    expect(counts['active'], 1248);
    expect(counts['expired'], 86);
  });
}
