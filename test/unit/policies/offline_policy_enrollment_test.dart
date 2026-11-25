import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:openimis_claim_policy_app/feature/policies/data/offline/policy_enrollment_database.dart';
import 'package:openimis_claim_policy_app/feature/policies/models/offline_policy_enrollment.dart';
import 'package:openimis_claim_policy_app/feature/policies/models/policy_enrollment.dart';

import 'policy_test_fakes.dart';

void main() {
  test('v3 payload round-trips premiums, cascade and optional identity', () {
    final original = enrollment('e1').copyWith(
      family: enrollment(
        'e1',
      ).family.copyWith(regionId: 1, districtId: 2, wardId: 3),
    );
    final json =
        jsonDecode(jsonEncode(original.toJson())) as Map<String, dynamic>;
    expect(json['schemaVersion'], 3);
    final restored = OfflinePolicyEnrollment.fromJson(json);
    expect(restored.family.wardId, 3);
    expect(restored.family.head.dateOfBirth, isNull);
    expect(restored.policies.single.premiums.single.receipt, 'R1');
    expect(
      restored.policies.single.premiums.single.payDate,
      DateTime(2026, 2, 1),
    );
  });

  test('v2 rows (named insurees, policies without premiums) still load', () {
    final v2 = {
      'schemaVersion': 2,
      'id': 'old',
      'family': {
        'application': 'hiv',
        'locationId': 8,
        'head': {
          'chfId': 'TARV1',
          'lastName': 'Doe',
          'otherNames': 'Jane',
          'genderId': 'F',
          'dateOfBirth': '1990-01-01T00:00:00.000',
          'isHead': true,
          'photoPath': '/tmp/x.jpg',
        },
      },
      'members': [],
      'policies': [
        {
          'familyId': 0,
          'enrolmentDate': '2026-01-01T00:00:00.000',
          'startDate': '2026-01-01T00:00:00.000',
          'expiryDate': '2026-12-31T00:00:00.000',
          'value': 1000,
          'productId': 5,
          'officerId': 6,
          'isChequeSante': false,
        },
      ],
      'createdAt': '2026-01-01T00:00:00.000Z',
    };
    final migrated = PolicyEnrollmentDatabase.migratePayload(v2);
    expect(
      migrated['schemaVersion'],
      OfflinePolicyEnrollment.currentSchemaVersion,
    );
    final restored = OfflinePolicyEnrollment.fromJson(migrated);
    expect(restored.family.head.lastName, 'Doe');
    expect(restored.family.head.photoPath, '/tmp/x.jpg');
    expect(restored.policies.single.premiums, isEmpty);
    expect(restored.policies.single.status, PolicyStatusCode.idle);
  });

  test('a family cannot hold the same insurance number twice', () {
    final base = enrollment('e2');
    expect(
      () => base.withMember(const PolicyInsureeDraft(chfId: ' 123456 ')),
      throwsFormatException,
    );
    final added = base.withMember(const PolicyInsureeDraft(chfId: '777'));
    expect(added.insurees.map((i) => i.chfId), ['123456', '777']);
    expect(added.withoutMember(0).members, isEmpty);
    expect(added.nextPremiumId, 2);
  });
}
