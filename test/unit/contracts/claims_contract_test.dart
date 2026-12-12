import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openimis_claim_policy_app/data/remote/api/service/dio_http_service.dart';
import 'package:openimis_claim_policy_app/data/remote/graphql/native_graphql_service.dart';
import 'package:openimis_claim_policy_app/feature/claims/data/local/claim_master_data_cache.dart';
import 'package:openimis_claim_policy_app/feature/claims/data/remote/claim_dtos.dart';
import 'package:openimis_claim_policy_app/feature/claims/models/claim_master_data.dart';
import 'package:openimis_claim_policy_app/feature/claims/models/claim_program.dart';
import 'package:openimis_claim_policy_app/feature/claims/models/claim_service_item_model.dart';
import 'package:openimis_claim_policy_app/feature/claims/models/claim_submission_model.dart';
import 'package:openimis_claim_policy_app/feature/claims/models/diagnosis_model.dart';
import 'package:openimis_claim_policy_app/feature/claims/models/remote_claim.dart';
import 'package:openimis_claim_policy_app/feature/claims/repositories/claim_repository.dart';
import 'package:openimis_claim_policy_app/feature/claims/repositories/claim_setup_repository.dart';

/// Claims contract tests: APK-shaped fixtures (test/fixtures/openimis/
/// claims_*.json) through the real queries, DTOs and repositories.
Map<String, dynamic> fixture(String name) =>
    jsonDecode(File('test/fixtures/openimis/$name.json').readAsStringSync())
        as Map<String, dynamic>;

typedef Route = String Function(Map<String, dynamic> variables);

class ClaimsFixtureServer extends Interceptor {
  ClaimsFixtureServer(this.routes);

  /// GraphQL operation name -> fixture chooser.
  final Map<String, Route> routes;
  final calls = <(String, Map<String, dynamic>)>[];

  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    final body = options.data as Map;
    final document = body['query'] as String;
    final name = RegExp(
      r'^\s*(?:query|mutation)\s+(\w+)',
    ).firstMatch(document)!.group(1)!;
    final variables = Map<String, dynamic>.from(
      (body['variables'] as Map?) ?? const {},
    );
    // CreateClaim inlines its input like the APK; read it back.
    final inline = document.indexOf('createClaim(input:');
    if (inline >= 0) {
      variables['input'] = _GraphQlLiteral(
        document,
        inline + 'createClaim(input:'.length,
      ).parse();
    }
    calls.add((name, variables));
    final route = routes[name];
    if (route == null) {
      return handler.reject(
        DioException(requestOptions: options, error: 'No fixture for $name'),
      );
    }
    handler.resolve(
      Response(
        requestOptions: options,
        statusCode: 200,
        data: {'data': fixture(route(variables))},
      ),
    );
  }

  List<String> get operations => calls.map((call) => call.$1).toList();
}

NativeGraphQLService graphqlWith(ClaimsFixtureServer server) {
  final dio = Dio(BaseOptions(baseUrl: 'https://example.test/'))
    ..interceptors.add(server);
  return NativeGraphQLService(DioHttpService(dio));
}

ClaimRepository repositoryWith(
  ClaimsFixtureServer server, [
  ClaimMasterDataStore? store,
]) {
  final graphql = graphqlWith(server);
  return ClaimRepository(
    DioHttpService(Dio()),
    store,
    graphql,
    Duration.zero,
    const Duration(seconds: 5),
  );
}

ClaimSubmission claim({
  ClaimProgram program = const ClaimProgram(id: '1', code: 'CSU', name: 'CSU'),
  String prefix = 'HF0001.2026.CSU.',
  String? testNumber,
  bool? tdr,
  List<ClaimedService> services = const [],
}) => ClaimSubmission(
  claimCode: '${prefix}0001',
  claimPrefix: prefix,
  healthFacility: 'HF0001',
  healthFacilityId: '31',
  claimAdmin: 'CA0001',
  claimAdminId: '41',
  insureeChfId: '120902348063',
  startDate: DateTime(2026, 10, 7),
  endDate: DateTime(2026, 10, 8),
  claimDate: DateTime(2026, 10, 8),
  visitType: ClaimVisitType.other,
  program: program,
  testNumber: testNumber,
  tdr: tdr,
  primaryDiagnosis: const Diagnosis(id: '101', code: 'A09', name: 'G'),
  services: services,
  items: [
    ClaimedItem(
      item: const MedicationItem(
        id: '2001',
        code: 'PARA',
        name: 'P',
        price: 100,
      ),
      quantity: 2,
    ),
  ],
);

Map<String, Route> uploadRoutes({
  String validate = 'claims_validate_claim_code_free',
  String insuree = 'claims_insuree',
  String cheque = 'claims_cheque_line_used',
  String mutationLog = 'mutation_log_success',
}) => {
  'ValidateClaimCode': (_) => validate,
  'ClaimInsuree': (_) => insuree,
  'ChequeImportLine': (_) => cheque,
  'CreateMobileClaim': (_) => 'claims_create_claim',
  'MobileClaimMutationStatus': (_) => mutationLog,
};

void main() {
  group('master data (APK start-up sequence)', () {
    late Directory directory;
    setUp(() async {
      directory = await Directory.systemTemp.createTemp('claims-contract-');
    });
    tearDown(() => directory.delete(recursive: true));

    test(
      'pages every catalogue and maps programmes, packages, prices',
      () async {
        final server = ClaimsFixtureServer({
          'GetControls': (_) => 'claims_controls',
          'GetClaimAdmins': (_) => 'claims_claim_admins',
          'ClaimDiagnoses': (v) => v['offset'] == 0
              ? 'claims_diagnoses_page1'
              : 'claims_diagnoses_page2',
          'ClaimPrograms': (_) => 'claims_programs',
          'GetHealthFacility': (_) => 'claims_health_facilities',
          'GetServices': (_) => 'claims_services',
          'ClaimMobileSetup': (_) => 'claims_payment_list',
          'GetMedications': (_) => 'claims_medications',
        });
        final store = ClaimMasterDataStore();
        final data = await ClaimSetupRepository(
          DioHttpService(Dio()),
          graphqlWith(server),
          store,
          ClaimMasterDataCache(directory: () async => directory),
        ).initialize('CA0001');

        expect(server.operations, [
          'GetControls',
          'GetClaimAdmins',
          'ClaimDiagnoses',
          'ClaimDiagnoses',
          'ClaimPrograms',
          'GetHealthFacility',
          'GetServices',
          'ClaimMobileSetup',
          'GetMedications',
        ]);
        // offset grows by 100 like the APK.
        expect(
          server.calls
              .where((call) => call.$1 == 'ClaimDiagnoses')
              .map((call) => call.$2['offset']),
          [0, 100],
        );
        expect(server.calls.firstWhere((c) => c.$1 == 'ClaimPrograms').$2, {
          'first': 10,
        });
        expect(
          server.calls.firstWhere((c) => c.$1 == 'GetServices').$2['hfId'],
          '31',
        );

        expect(data.administrator.id, '41');
        expect(data.administrator.healthFacilityId, '31');
        expect(data.administrator.healthFacilityName, 'Hopital de district');
        expect(data.administrator.programIds, ['1', '2', '4']);
        expect(data.diagnoses.map((d) => d.id), ['101', '102']);
        expect(data.adjustability('GuaranteeNo'), 'N');
        expect(data.adjustability('Unknown'), 'M');
        // Facility {1,2,3,4} ∩ administrator {1,2,4}.
        expect(data.eligiblePrograms.map((p) => p.code), ['CSU', 'CCS', 'PAL']);

        final consultation = data.services.firstWhere((s) => s.code == 'CONS');
        expect(consultation.id, '1001');
        expect(consultation.price, 1200, reason: 'price-list price wins');
        expect(consultation.programId, '1');
        final package = data.services.firstWhere((s) => s.code == 'ACC');
        expect(package.packageType, 'P');
        expect(package.subServices.single.code, 'CONS');
        expect(package.subServices.single.maxQuantity, 1);
        expect(package.subServices.single.price, '1500.00');
        expect(package.subItems.single.code, 'PARA');
        expect(package.subItems.single.maxQuantity, 2);
        // Items keep the GetMedications price (APK), not the price list.
        expect(data.items.single.price, 100);
        expect(data.items.single.id, '2001');
        expect(store.value, same(data));
      },
    );

    test('rejects a code missing from GetClaimAdmins', () async {
      final server = ClaimsFixtureServer({
        'GetControls': (_) => 'claims_controls',
        'GetClaimAdmins': (_) => 'claims_claim_admins',
      });
      await expectLater(
        ClaimSetupRepository(
          DioHttpService(Dio()),
          graphqlWith(server),
          ClaimMasterDataStore(),
          ClaimMasterDataCache(directory: () async => directory),
        ).initialize('UNKNOWN'),
        throwsA(isA<FormatException>()),
      );
    });
  });

  group('upload (SynchronizeService.handleUploadClaims)', () {
    test('runs ValidateClaimCode -> GetInsuree -> CreateClaim -> CheckMutation '
        'with the APK input', () async {
      final server = ClaimsFixtureServer(uploadRoutes());
      final outcome = await repositoryWith(server).uploadClaim(
        claim(
          services: [
            ClaimedService(
              service: const MedicalService(
                id: '1002',
                code: 'ACC',
                name: 'Accouchement',
                price: 0,
                packageType: 'P',
              ),
              price: 2000,
              packageEntries: [
                ClaimedPackageEntry(
                  code: 'CONS',
                  type: 'S',
                  quantity: 1,
                  price: '1500.00',
                ),
                ClaimedPackageEntry(
                  code: 'PARA',
                  type: 'I',
                  quantity: 2,
                  price: '250.00',
                ),
              ],
            ),
          ],
        ),
      );

      expect(outcome.isSuccess, isTrue);
      expect(server.operations, [
        'ValidateClaimCode',
        'ClaimInsuree',
        'CreateMobileClaim',
        'MobileClaimMutationStatus',
      ]);
      expect(server.calls.first.$2, {'claimCode': 'HF0001.2026.CSU.0001'});
      final input =
          server.calls
                  .firstWhere((c) => c.$1 == 'CreateMobileClaim')
                  .$2['input']
              as Map;
      // Every key must be one the APK's inline document
      // (CreateClaimGraphQLRequest) writes; the server rejects others.
      expect(_apkCreateClaimInputFields, containsAll(input.keys));
      for (final service in (input['services'] as List).cast<Map>()) {
        expect(_apkClaimServiceInputFields, containsAll(service.keys));
        for (final sub in (service['serviceServiceSet'] as List).cast<Map>()) {
          expect(_apkSubServiceInputFields, containsAll(sub.keys));
        }
        for (final sub in (service['serviceItemSet'] as List).cast<Map>()) {
          expect(_apkSubItemInputFields, containsAll(sub.keys));
        }
      }
      for (final item in (input['items'] as List).cast<Map>()) {
        expect(_apkClaimItemInputFields, containsAll(item.keys));
      }

      expect(input['code'], 'HF0001.2026.CSU.0001');
      expect(input['insureeId'], 501, reason: 'relay id decoded');
      expect(input['adminId'], 41);
      expect(input['healthFacilityId'], 31);
      expect(input['icdId'], 101);
      expect(input['program'], 1);
      expect(input['dateFrom'], '2026-10-07');
      expect(input['dateTo'], '2026-10-08');
      expect(input['dateClaimed'], '2026-10-08');
      expect(input['visitType'], 'O');
      expect(input['source'], 'MOB');
      expect(input.containsKey('guaranteeId'), isFalse);
      expect(input.containsKey('testNumber'), isFalse);
      expect(input['items'], [
        {
          'itemId': 2001,
          'priceAsked': '100.0',
          'qtyProvided': '2',
          'status': 1,
        },
      ]);
      expect(input['services'], [
        {
          'serviceId': 1002,
          'priceAsked': '2000.0',
          'qtyProvided': '1',
          'serviceServiceSet': [
            {
              'subServiceCode': 'CONS',
              'qtyAsked': '1',
              'priceAsked': '1500.00',
              'qtyProvided': '1',
            },
          ],
          'serviceItemSet': [
            {
              'subItemCode': 'PARA',
              'qtyAsked': '2',
              'priceAsked': '250.00',
              'qtyProvided': '2',
            },
          ],
          'status': 1,
        },
      ]);
    });

    test('PAL sends testNumber and tdr', () async {
      final server = ClaimsFixtureServer(uploadRoutes());
      await repositoryWith(server).uploadClaim(
        claim(
          program: const ClaimProgram(id: '4', code: 'PAL', name: 'Paludisme'),
          prefix: 'HF0001.2026.PAL.',
          testNumber: 'T-42',
          tdr: true,
        ),
      );
      final input =
          server.calls
                  .firstWhere((c) => c.$1 == 'CreateMobileClaim')
                  .$2['input']
              as Map;
      expect(input['testNumber'], 'T-42');
      expect(input['tdr'], true);
    });

    test('taken claim code stops before any other call', () async {
      final server = ClaimsFixtureServer(
        uploadRoutes(validate: 'claims_validate_claim_code_taken'),
      );
      final outcome = await repositoryWith(server).uploadClaim(claim());
      expect(outcome.message, ClaimUploadMessages.claimNumberExists);
      expect(server.operations, ['ValidateClaimCode']);
    });

    test('unknown insuree', () async {
      final server = ClaimsFixtureServer(
        uploadRoutes(insuree: 'claims_insuree_not_found'),
      );
      final outcome = await repositoryWith(server).uploadClaim(claim());
      expect(outcome.message, ClaimUploadMessages.noInsureeFound);
      expect(server.operations, ['ValidateClaimCode', 'ClaimInsuree']);
    });

    const cheque = ClaimProgram(id: '2', code: 'CCS', name: 'Chèque Santé');
    for (final (fixtureName, message) in [
      ('claims_cheque_line_missing', ClaimUploadMessages.invalidChequeNumber),
      ('claims_cheque_line_new', ClaimUploadMessages.nonUsedChequeNumber),
    ]) {
      test('Chèque Santé $fixtureName is refused', () async {
        final server = ClaimsFixtureServer(uploadRoutes(cheque: fixtureName));
        final outcome = await repositoryWith(
          server,
        ).uploadClaim(claim(program: cheque, prefix: 'CHQ123456'));
        expect(outcome.message, message);
        expect(server.operations.last, 'ChequeImportLine');
        expect(server.calls.last.$2, {'chequeImportLineCode': 'CHQ123456'});
      });
    }

    test('Chèque Santé with a used cheque is created', () async {
      final server = ClaimsFixtureServer(uploadRoutes());
      final outcome = await repositoryWith(
        server,
      ).uploadClaim(claim(program: cheque, prefix: 'CHQ123456'));
      expect(outcome.isSuccess, isTrue);
      expect(server.operations, [
        'ValidateClaimCode',
        'ClaimInsuree',
        'ChequeImportLine',
        'CreateMobileClaim',
        'MobileClaimMutationStatus',
      ]);
    });

    test('mutation log error is reported with its detail', () async {
      final server = ClaimsFixtureServer(
        uploadRoutes(mutationLog: 'mutation_log_error'),
      );
      final outcome = await repositoryWith(server).uploadClaim(claim());
      expect(outcome.message, ClaimUploadMessages.serverError);
      expect(outcome.detail, contains(' - CHFID already exists'));
    });
  });

  test('GetClaims maps the APK selection', () async {
    final server = ClaimsFixtureServer({
      'GetClaims': (_) => 'claims_get_claims',
    });
    final claims = await repositoryWith(server).fetchClaims(
      claimAdministratorCode: 'CA0001',
      status: RemoteClaimStatus.rejected,
      visitDateFrom: DateTime(2026, 10, 1),
    );
    expect(server.calls.single.$2, {
      'claim_administrator_code': 'CA0001',
      'status_claim': 1,
      'visit_date_from': '2026-10-01',
      'visit_date_to': null,
      'processed_date_from': null,
      'processed_date_to': null,
    });
    final remote = claims.single;
    expect(remote.code, 'HF0001.2026.CSU.0001');
    expect(remote.status, RemoteClaimStatus.rejected);
    expect(remote.patientName, 'Doe Jane');
    expect(remote.programName, 'CSU');
    expect(remote.mainDiagnosis, 'Gastroenteritis');
    expect(remote.secondaryDiagnoses, ['Paludisme']);
    expect(remote.claimed, 1100);
    expect(remote.dateFrom, DateTime(2026, 10, 7));
    expect(remote.services.single.quantityProvided, '1.00');
    expect(remote.items.single.priceValuated, '100.00');
  });

  test('decodeRelayId handles relay, numeric and raw ids', () {
    expect(
      decodeRelayId(base64.encode(utf8.encode('InsureeGQLType:501'))),
      '501',
    );
    expect(decodeRelayId(501), '501');
    expect(decodeRelayId('42'), '42');
    expect(decodeRelayId(null), isNull);
  });
}

// Fields written by the Claims APK's inline CreateClaim document
// (network/request/CreateClaimGraphQLRequest.java).
const _apkCreateClaimInputFields = {
  'clientMutationId',
  'clientMutationLabel',
  'code',
  'insureeId',
  'adminId',
  'dateFrom',
  'dateTo',
  'icdId',
  'dateClaimed',
  'healthFacilityId',
  'program',
  'visitType',
  'source',
  'testNumber',
  'tdr',
  'services',
  'items',
};
const _apkClaimServiceInputFields = {
  'serviceId',
  'priceAsked',
  'qtyProvided',
  'serviceServiceSet',
  'serviceItemSet',
  'status',
};
const _apkClaimItemInputFields = {
  'itemId',
  'priceAsked',
  'qtyProvided',
  'status',
};
const _apkSubServiceInputFields = {
  'subServiceCode',
  'qtyAsked',
  'priceAsked',
  'qtyProvided',
};
const _apkSubItemInputFields = {
  'subItemCode',
  'qtyAsked',
  'priceAsked',
  'qtyProvided',
};

/// Minimal GraphQL input-literal reader for the inlined CreateClaim input.
class _GraphQlLiteral {
  _GraphQlLiteral(this.text, this.index);

  final String text;
  int index;

  Object? parse() {
    _skip();
    final char = text[index];
    if (char == '{') {
      index++;
      final map = <String, dynamic>{};
      while (true) {
        _skip();
        if (text[index] == '}') {
          index++;
          return map;
        }
        final key = RegExp(r'\w+').matchAsPrefix(text, index)!.group(0)!;
        index += key.length;
        _skip();
        index++; // ':'
        map[key] = parse();
      }
    }
    if (char == '[') {
      index++;
      final list = <Object?>[];
      while (true) {
        _skip();
        if (text[index] == ']') {
          index++;
          return list;
        }
        list.add(parse());
      }
    }
    if (char == '"') {
      final match = RegExp(r'"(?:[^"\\]|\\.)*"').matchAsPrefix(text, index)!;
      index = match.end;
      return jsonDecode(match.group(0)!);
    }
    final token = RegExp(r'[\w.\-]+').matchAsPrefix(text, index)!.group(0)!;
    index += token.length;
    return switch (token) {
      'true' => true,
      'false' => false,
      'null' => null,
      _ => num.parse(token),
    };
  }

  void _skip() {
    while (index < text.length && ' \n\t,'.contains(text[index])) {
      index++;
    }
  }
}
