import 'dart:io';

import 'package:dio/dio.dart';
import 'package:openimis_claim_policy_app/data/remote/api/client/openimis_mock_interceptor.dart';
import 'package:openimis_claim_policy_app/data/remote/api/service/dio_http_service.dart';
import 'package:openimis_claim_policy_app/data/remote/graphql/native_graphql_service.dart';
import 'package:openimis_claim_policy_app/feature/claims/models/claim_master_data.dart';
import 'package:openimis_claim_policy_app/feature/claims/data/local/claim_master_data_cache.dart';
import 'package:openimis_claim_policy_app/feature/claims/repositories/claim_setup_repository.dart';
import 'package:openimis_claim_policy_app/feature/login/models/login_request_model.dart';
import 'package:openimis_claim_policy_app/feature/login/repositories/openimis_auth_repository.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late DioHttpService http;
  late Directory cacheDirectory;
  late ClaimMasterDataCache cache;

  setUp(() async {
    cacheDirectory = await Directory.systemTemp.createTemp('claim-cache-test-');
    cache = ClaimMasterDataCache(directory: () async => cacheDirectory);
    final dio = Dio(BaseOptions(baseUrl: 'https://api.github.com/'));
    dio.interceptors.add(OpenImisMockInterceptor(forceDemo: true));
    http = DioHttpService(dio);
  });

  tearDown(() async {
    if (await cacheDirectory.exists()) {
      await cacheDirectory.delete(recursive: true);
    }
  });

  test('uses the Java app FHIR login contract', () async {
    final result = await OpenImisAuthRepository(http).login(
      const LoginRequestModel(userName: 'RHOS0011', password: 'RHOS0011'),
    );
    expect(result.token, contains('RHOS0011'));
    expect(result.expiresOn, greaterThan(0));
  });

  test('validates Claim Admin and synchronizes mapped master data', () async {
    final progress = <String>[];
    final store = ClaimMasterDataStore();
    final repository = ClaimSetupRepository(
      http,
      NativeGraphQLService(http),
      store,
      cache,
    );
    final result = await repository.initialize(
      'RHOS0011',
      onProgress: progress.add,
    );

    expect(result.administrator.code, 'RHOS0011');
    expect(result.administrator.healthFacilityCode, 'RAHOS001');
    expect(result.administrator.healthFacilityName, 'Rapta District Hospital');
    expect(result.diagnoses, isNotEmpty);
    // Demo server pages GetServices / GetMedications by offset (+100).
    expect(result.services, hasLength(250));
    expect(result.items, hasLength(150));
    expect(result.programs.map((program) => program.code), [
      'CSU',
      'CCS',
      'VIH',
      'PAL',
    ]);
    // Price-list price wins for services; items keep GetMedications price.
    expect(result.services.singleWhere((item) => item.code == 'A1').price, 15);
    expect(result.items.singleWhere((item) => item.code == '0176').price, 2.5);
    expect(
      result.services
          .singleWhere((item) => item.code == 'SHARED-CCS')
          .programId,
      '2',
    );
    expect(
      result.services.singleWhere((item) => item.code == 'PKG01').subItems,
      hasLength(1),
    );
    expect(result.eligiblePrograms.map((p) => p.code), [
      'CSU',
      'CCS',
      'VIH',
      'PAL',
    ]);
    expect(store.value, same(result));
    expect(
      store.value?.administrator.healthFacilityCode,
      result.administrator.healthFacilityCode,
    );
    expect(progress, [
      'Validating Claim Administrator…',
      'Checking for updates',
      'Programs…',
      'Diagnoses, Services, Items…',
    ]);
  });

  test(
    'matches the Claim Admin code case-insensitively like the APK',
    () async {
      final repository = ClaimSetupRepository(
        http,
        NativeGraphQLService(http),
        ClaimMasterDataStore(),
        cache,
      );
      final result = await repository.initialize('rhos0011');

      // The server's spelling is kept for the session and later calls.
      expect(result.administrator.code, 'RHOS0011');
      expect(result.administrator.healthFacilityCode, 'RAHOS001');
    },
  );

  test(
    'restores the saved catalogue after a restart without the network',
    () async {
      await ClaimSetupRepository(
        http,
        NativeGraphQLService(http),
        ClaimMasterDataStore(),
        cache,
      ).initialize('RHOS0011');

      // New process: empty memory, and any request would fail.
      final offlineDio = Dio(BaseOptions(baseUrl: 'https://offline.invalid/'))
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (options, handler) => handler.reject(
              DioException(requestOptions: options, error: 'network used'),
            ),
          ),
        );
      final offlineHttp = DioHttpService(offlineDio);
      final store = ClaimMasterDataStore();
      final restored = await ClaimSetupRepository(
        offlineHttp,
        NativeGraphQLService(offlineHttp),
        store,
        cache,
      ).restoreSaved('rhos0011');

      expect(restored, isNotNull);
      expect(restored!.isComplete, isTrue);
      expect(store.value, same(restored));
      expect(restored.administrator.code, 'RHOS0011');
    },
  );

  test(
    'entering a code with a saved catalogue skips the download until refresh',
    () async {
      await ClaimSetupRepository(
        http,
        NativeGraphQLService(http),
        ClaimMasterDataStore(),
        cache,
      ).initialize('RHOS0011');

      var requests = 0;
      final countingDio = Dio(BaseOptions(baseUrl: 'https://api.github.com/'))
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (options, handler) {
              requests++;
              handler.next(options);
            },
          ),
        )
        ..interceptors.add(OpenImisMockInterceptor(forceDemo: true));
      final countingHttp = DioHttpService(countingDio);
      final repository = ClaimSetupRepository(
        countingHttp,
        NativeGraphQLService(countingHttp),
        ClaimMasterDataStore(),
        cache,
      );

      final saved = await repository.initialize('rhos0011');
      expect(saved.isComplete, isTrue);
      expect(requests, 0);

      await repository.initialize('RHOS0011', refresh: true);
      expect(requests, greaterThan(0));
    },
  );

  test('rejects a blank Claim Admin code before network calls', () async {
    final repository = ClaimSetupRepository(
      http,
      NativeGraphQLService(http),
      ClaimMasterDataStore(),
      cache,
    );
    await expectLater(
      repository.initialize('  '),
      throwsA(isA<FormatException>()),
    );
  });
}
