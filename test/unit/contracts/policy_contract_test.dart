import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openimis_claim_policy_app/data/remote/api/api_endpoints.dart';
import 'package:openimis_claim_policy_app/data/remote/api/service/dio_http_service.dart';
import 'package:openimis_claim_policy_app/data/remote/graphql/native_graphql_service.dart';
import 'package:openimis_claim_policy_app/feature/policies/models/policy_enrollment.dart';
import 'package:openimis_claim_policy_app/feature/policies/repositories/policy_enrollment_repository.dart';
import 'package:openimis_claim_policy_app/feature/policies/repositories/policy_renewal_repository.dart';

/// Policies APK contracts (CSU 2.4.5 / VIH 2.4.2): request shape sent by the
/// repositories and parsing of the response fixtures in
/// test/fixtures/openimis.
Map<String, dynamic> fixture(String name) =>
    jsonDecode(File('test/fixtures/openimis/$name.json').readAsStringSync())
        as Map<String, dynamic>;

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
        return handler.resolve(
          Response(
            requestOptions: options,
            statusCode: 200,
            data: {'data': fixture(entry.value)},
          ),
        );
      }
    }
    handler.reject(
      DioException(requestOptions: options, error: 'No fixture for request'),
    );
  }

  Map<String, dynamic> input([int index = 0]) => Map<String, dynamic>.from(
    (requests[index].data as Map)['variables']['input'] as Map,
  );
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

  final policy = PolicyDraft(
    familyId: 0,
    enrolmentDate: DateTime(2026, 1, 15),
    startDate: DateTime(2026, 1, 15),
    expiryDate: DateTime(2027, 1, 14),
    value: 15000,
    productId: 5,
    officerId: 6,
    policyNumber: ' CC240524 ',
    pregnancyAge: 12,
  );
  final premium = PolicyPremiumDraft(
    localId: 3,
    amount: 15000,
    receipt: 'RC-1',
    payDate: DateTime(2026, 1, 20),
    payType: 'M',
    payerId: 4,
  );

  group('GetFamily (MobileFamilyByHead)', () {
    test('APK selection; head DOB, legacyId as string', () async {
      final server = serve({'MobileFamilyByHead': 'family_by_head_legacy_id'});
      final family = await PolicyEnrollmentRepository(
        graphql,
      ).familyForHead('123456789');
      expect(family.id, 42);
      expect(family.uuid, 'family-uuid');
      expect(family.headDateOfBirth, DateTime(1985, 2, 1));
      final body = server.requests.single.data as Map;
      expect(body['variables'], {'headChfId': '123456789'});
      expect(
        body['query'],
        contains('families(headInsuree_ChfId: \$headChfId, first: 1)'),
      );
      expect(body['query'], contains('members(validityTo_Isnull: true)'));
    });

    test('global ID only is decoded; no edge means not found', () async {
      serve({'MobileFamilyByHead': 'family_by_head_global_id_only'});
      final decoded = await PolicyEnrollmentRepository(
        graphql,
      ).familyForHead('1');
      expect(decoded.id, 42);
      expect(decoded.headDateOfBirth, DateTime(1985, 2, 1));

      dio.interceptors.clear();
      serve({'MobileFamilyByHead': 'family_by_head_not_found'});
      await expectLater(
        PolicyEnrollmentRepository(graphql).familyForHead('1'),
        throwsA(isA<PolicyRecordNotFound>()),
      );
    });
  });

  group('CreatePolicy', () {
    test('CSU input sends policyNumber and pregnancyAge', () async {
      final server = serve({'CreateMobilePolicy': 'create_policy'});
      final result = await PolicyEnrollmentRepository(graphql).createPolicy(
        policy,
        application: PolicyApplication.csu,
        familyId: 42,
        clientMutationId: 'm-policy',
      );
      expect(result.internalId, 501);
      expect(server.input(), {
        'clientMutationId': 'm-policy',
        'clientMutationLabel': 'Create Policy',
        'familyId': 42,
        'enrollDate': '2026-01-15',
        'startDate': '2026-01-15',
        'expiryDate': '2027-01-14',
        'value': 15000.0,
        'productId': 5,
        'officerId': 6,
        'policyNumber': 'CC240524',
        'pregnancyAge': 12,
      });
    });

    test('VIH input has no policyNumber or pregnancyAge', () async {
      final server = serve({'CreateMobilePolicy': 'create_policy'});
      await PolicyEnrollmentRepository(graphql).createPolicy(
        policy,
        application: PolicyApplication.hiv,
        familyId: 42,
        clientMutationId: 'm-policy',
      );
      expect(server.input().keys, isNot(contains('policyNumber')));
      expect(server.input().keys, isNot(contains('pregnancyAge')));
    });
  });

  group('GetPolicy + CreatePremium', () {
    test('GetPolicy returns the last policy UUID by enrol date', () async {
      final server = serve({'GetPolicy': 'get_policy'});
      expect(
        await PolicyEnrollmentRepository(graphql).lastPolicyUuid('family-uuid'),
        'policy-uuid-2',
      );
      final body = server.requests.single.data as Map;
      expect(body['variables'], {'familyUuid': 'family-uuid'});
      expect(
        body['query'],
        contains(
          'policiesByFamily(orderBy: "enrollDate", familyUuid: \$familyUuid, last: 1)',
        ),
      );

      dio.interceptors.clear();
      serve({'GetPolicy': 'get_policy_empty'});
      await expectLater(
        PolicyEnrollmentRepository(graphql).lastPolicyUuid('f'),
        throwsA(isA<PolicyRecordNotFound>()),
      );
    });

    test('CSU premium input (payer not sent)', () async {
      final server = serve({'CreatePremium': 'create_premium'});
      await PolicyEnrollmentRepository(graphql).createPremium(
        premium,
        application: PolicyApplication.csu,
        policyUuid: 'policy-uuid-2',
        clientMutationId: 'm-premium',
      );
      expect(server.input(), {
        'clientMutationId': 'm-premium',
        'clientMutationLabel': 'Create Premium',
        'policyUuid': 'policy-uuid-2',
        'amount': 15000.0,
        'receipt': 'RC-1',
        'payDate': '2026-01-20',
        'payType': 'M',
        'isPhotoFee': false,
      });
    });

    test('VIH premium input adds the local id and isOffline', () async {
      final server = serve({'CreatePremium': 'create_premium'});
      await PolicyEnrollmentRepository(graphql).createPremium(
        premium,
        application: PolicyApplication.hiv,
        policyUuid: 'policy-uuid-2',
        clientMutationId: 'm-premium',
      );
      expect(server.input()['id'], 3);
      expect(server.input()['isOffline'], isTrue);
    });
  });

  group('VIH beneficiaries', () {
    test(
      'CreateFamily head carries the marker email and cardIssued false',
      () async {
        final server = serve({'CreateMobileFamily': 'create_policy'});
        await PolicyEnrollmentRepository(graphql)
            .createFamily(
              PolicyFamilyDraft(
                application: PolicyApplication.hiv,
                locationId: 8,
                head: PolicyInsureeDraft(
                  chfId: 'TARV1',
                  lastName: ' ',
                  otherNames: ' ',
                  genderId: 'F',
                  dateOfBirth: DateTime(1990, 4, 12),
                ),
              ),
              clientMutationId: 'm-family',
            )
            .catchError(
              (_) => const EnrollmentMutationResult(clientMutationId: ''),
            );
        final input = server.input();
        expect(input['clientMutationLabel'], 'Create beneficiary');
        expect(input['locationId'], 8);
        expect(input['isOffline'], isTrue);
        expect(input['headInsuree'], {
          'chfId': 'TARV1',
          'lastName': ' ',
          'otherNames': ' ',
          'genderId': 'F',
          'dob': '1990-04-12',
          'cardIssued': false,
          'email': hivInsureeMarkerEmail,
        });
      },
    );

    test(
      'GetInsureeInquire gives the member UUID; none means not found',
      () async {
        final server = serve({'GetInsureeInquire': 'policy_insuree_inquire'});
        expect(
          await PolicyEnrollmentRepository(graphql).insureeUuid('TARV7'),
          'insuree-uuid-7',
        );
        expect(
          (server.requests.single.data as Map)['query'],
          contains('insurees(chfId: \$chfId, ignoreLocation: true)'),
        );
        dio.interceptors.clear();
        serve({'GetInsureeInquire': 'policy_insuree_inquire_not_found'});
        await expectLater(
          PolicyEnrollmentRepository(graphql).insureeUuid('X'),
          throwsA(isA<PolicyRecordNotFound>()),
        );
      },
    );
  });

  test('insuree for edit: any beneficiary, no marker-email check', () async {
    serve({'MobileInsureeForEdit': 'insuree_for_edit'});
    final draft = await PolicyEnrollmentRepository(
      graphql,
    ).insureeForEdit('HIV00123');
    expect(draft.uuid, 'ins-uuid');
    expect(draft.genderId, 'F');
    expect(draft.familyId, 17);
    expect(draft.dateOfBirth, DateTime(1990, 4, 12));
  });

  test('mutation log status parses numbers, strings and details', () async {
    serve({'MobileMutationStatus': 'mutation_log_success'});
    expect(
      (await PolicyEnrollmentRepository(
        graphql,
      ).mutationStatus('m'))?.succeeded,
      isTrue,
    );
    dio.interceptors.clear();
    serve({'MobileMutationStatus': 'mutation_log_error'});
    await expectLater(
      PolicyEnrollmentRepository(
        graphql,
      ).waitForMutation('m', message: 'Error'),
      throwsA(
        isA<PolicyMutationException>().having(
          (e) => e.message,
          'message',
          contains('CHFID already exists'),
        ),
      ),
    );
  });

  group('renewals (APK GetRenewals / DeleteRenewal)', () {
    test('GetRenewals maps global IDs, officer and insuree', () async {
      serve({'GetRenewals': 'get_renewals'});
      final renewal = (await PolicyRenewalRepository(
        graphql,
        http,
      ).fetchRenewals()).single;
      expect(renewal.id, 12);
      expect(renewal.uuid, 'renewal-uuid-12');
      expect(renewal.policyId, 102);
      expect(renewal.officerCode, 'E0001');
      expect(renewal.chfId, '123456789');
      expect(renewal.productCode, 'CSU01');
      expect(renewal.villageName, 'Village A');
      expect(renewal.renewalPromptDate, DateTime(2026, 12, 1));
    });

    test('deleting by ID looks the UUID up and sends only uuids', () async {
      final server = serve({
        'GetRenewals': 'get_renewals',
        'DeleteRenewal': 'delete_renewal',
      });
      await PolicyRenewalRepository(graphql, http).deleteRenewalById(12);
      expect(server.input(1), {
        'uuids': ['renewal-uuid-12'],
      });
      expect(
        (server.requests.map((r) => (r.data as Map)['query'].toString())),
        everyElement(isNot(contains('renewPolicy'))),
      );
      await expectLater(
        PolicyRenewalRepository(graphql, http).deleteRenewalById(99),
        throwsA(isA<PolicyRecordNotFound>()),
      );
    });

    test('a server without the renewal API reports it clearly', () async {
      // Live test-csuapps server: the Cameroon policy module has no
      // policyRenewals / deletePolicyRenewals.
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) => handler.reject(
            DioException(
              requestOptions: options,
              type: DioExceptionType.badResponse,
              response: Response(
                requestOptions: options,
                statusCode: 400,
                data: {
                  'errors': [
                    {
                      'message':
                          'Cannot query field "policyRenewals" on type "Query". '
                          'Did you mean "policyValues", "policies" or '
                          '"policyOfficers"?',
                    },
                  ],
                },
              ),
            ),
          ),
        ),
      );
      await expectLater(
        PolicyRenewalRepository(graphql, http).fetchRenewals(),
        throwsA(isA<PolicyRenewalsUnavailable>()),
      );
    });

    test('receipt check posts ReceiptNo/CHFID with api-version 3', () async {
      final requests = <RequestOptions>[];
      var answer = 'true';
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            requests.add(options);
            handler.resolve(
              Response(requestOptions: options, statusCode: 200, data: answer),
            );
          },
        ),
      );
      final repository = PolicyRenewalRepository(graphql, http);
      expect(
        await repository.checkReceipt(receiptNo: 'RC', chfId: '123'),
        ReceiptCheck.accepted,
      );
      expect(requests.single.path, ApiEndpoints.premiumReceipt);
      expect(requests.single.method, 'POST');
      expect(requests.single.headers['api-version'], '3');
      expect(requests.single.data, {'ReceiptNo': 'RC', 'CHFID': '123'});
      answer = 'false';
      expect(
        await repository.checkReceipt(receiptNo: 'RC', chfId: '123'),
        ReceiptCheck.alreadyUsed,
      );
    });
  });
}
