import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openimis_claim_policy_app/data/remote/api/api_endpoints.dart';
import 'package:openimis_claim_policy_app/data/remote/api/service/dio_http_service.dart';
import 'package:openimis_claim_policy_app/data/remote/graphql/native_graphql_service.dart';
import 'package:openimis_claim_policy_app/feature/insuree/models/insuree_model.dart';
import 'package:openimis_claim_policy_app/feature/insuree/repositories/insuree_repository.dart';

/// GraphQL operation name -> fixture in test/fixtures/openimis.
class FixtureServer extends Interceptor {
  FixtureServer(this.byOperation);

  final Map<String, String> byOperation;
  final requests = <RequestOptions>[];

  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    requests.add(options);
    final body = options.data is Map ? options.data as Map : const {};
    final document = body['query']?.toString() ?? '';
    for (final entry in byOperation.entries) {
      if (document.contains(entry.key)) {
        final data = jsonDecode(
          File('test/fixtures/openimis/${entry.value}.json').readAsStringSync(),
        );
        return handler.resolve(
          Response(
            requestOptions: options,
            statusCode: 200,
            data: {'data': data},
          ),
        );
      }
    }
    handler.reject(
      DioException(requestOptions: options, error: 'No fixture for request'),
    );
  }
}

/// Contract of the APK enquiry (`GetInsureeInquire` + `Images/Updated`),
/// fed from test/fixtures/openimis/insuree_inquire*.json.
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

  group('insuree enquiry (APK GetInsureeInquire)', () {
    test('sends the APK query and maps product limits and balances', () async {
      final server = serve({'GetInsureeInquire': 'insuree_inquire'});
      final insuree = await InsureeRepository(
        graphql,
      ).getInsureeByChfId('123456789');

      final body = server.requests.single.data as Map;
      expect(server.requests.single.path, ApiEndpoints.graphql);
      expect(body['variables'], {'chfId': '123456789'});
      expect(
        body['query'],
        contains('insurees(chfId: \$chfId, ignoreLocation: true)'),
      );

      expect(insuree!.chfId, '123456789');
      expect(insuree.id, '42');
      expect(insuree.uuid, endsWith('000000000042'));
      expect(insuree.familyUuid, endsWith('000000000017'));
      expect(insuree.fullName, 'DOE Jane');
      expect(insuree.dob, '1985-02-01');
      expect(insuree.gender, 'Female');
      expect(insuree.photoPath, 'Images/Updated/123456789_E0001_20240101.jpg');
      expect(insuree.photoBytes, isNull);
      expect(insuree.isCovered, isTrue);

      final active = insuree.policies.first;
      expect(active.code, 'CSU01');
      expect(active.name, 'CSU Standard');
      expect(active.status, InsureePolicyStatus.active);
      expect(active.enrollDate, '2026-01-10');
      expect(active.expiryDate, '2027-01-09');
      expect(active.value, 15000.0);
      expect(active.deductibleType, 1.1);
      expect(active.deductibleIp, 0.0);
      expect(active.deductibleOp, isNull);
      expect(active.ceilingIp, 300000.0);
      expect(active.ceilingOp, 150000.0);
      expect(active.totalVisitsLeft, 3);
      expect(active.totalConsultationsLeft, 6);
      expect(active.totalAdmissionsLeft, 2);
      expect(active.totalAntenatalLeft, 4);
      expect(active.totalDeliveriesLeft, 1);
      expect(active.totalSurgeriesLeft, isNull);
      expect(active.consultationAmountLeft, 2500.5);
      expect(active.antenatalAmountLeft, 20000.0);
      expect(active.deliveryAmountLeft, 45000.0);

      final expired = insuree.policies.last;
      expect(expired.status, InsureePolicyStatus.expired);
      expect(expired.expiryDate, '2025-01-09');
      expect(expired.isActive, isFalse);
    });

    test('no edge means not found', () async {
      serve({'GetInsureeInquire': 'insuree_inquire_not_found'});
      expect(await InsureeRepository(graphql).getInsureeByChfId('0'), isNull);
    });

    test('photo is downloaded from Images/Updated/{file name}', () async {
      final requests = <RequestOptions>[];
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            requests.add(options);
            handler.resolve(
              Response(
                requestOptions: options,
                statusCode: 200,
                data: [1, 2, 3],
              ),
            );
          },
        ),
      );
      final bytes = await InsureeRepository(
        graphql,
        http,
      ).downloadPhoto('Images/Updated/123456789_E0001_20240101.jpg');
      expect(bytes, [1, 2, 3]);
      expect(
        requests.single.path,
        'Images/Updated/123456789_E0001_20240101.jpg',
      );
      expect(requests.single.method, 'GET');
      expect(requests.single.responseType, ResponseType.bytes);
    });
  });
}
