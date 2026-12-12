import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openimis_claim_policy_app/feature/insuree/repositories/insuree_repository.dart';
import 'package:openimis_claim_policy_app/feature/policies/data/demo/demo_policy_repositories.dart';
import 'package:openimis_claim_policy_app/feature/policies/models/policy_enrollment.dart';
import 'package:openimis_claim_policy_app/feature/policies/repositories/policy_enrollment_repository.dart';
import 'package:openimis_claim_policy_app/feature/policies/repositories/policy_renewal_repository.dart';
import 'package:openimis_claim_policy_app/feature/policies/repositories/report_repository.dart';

void main() {
  late ProviderContainer container;
  setUp(
    () => container = ProviderContainer(
      overrides: demoPolicyRepositoryOverrides(),
    ),
  );
  tearDown(() => container.dispose());

  test('demo overrides replace every policies repository', () {
    expect(
      container.read(policyEnrollmentRepositoryProvider),
      isA<DemoPolicyEnrollmentRepository>(),
    );
    expect(
      container.read(insureeRepositoryProvider),
      isA<DemoInsureeRepository>(),
    );
    expect(
      container.read(policyRenewalRepositoryProvider),
      isA<DemoPolicyRenewalRepository>(),
    );
    expect(
      container.read(reportRepositoryProvider),
      isA<DemoReportRepository>(),
    );
  });

  test('demo enrolment follows the APK upload contract', () async {
    final repository = container.read(policyEnrollmentRepositoryProvider);
    // CSU heads (digits) already exist on the demo server.
    final csu = await repository.familyForHead('123456');
    expect(csu.headDateOfBirth, isNotNull);

    final family = PolicyFamilyDraft(
      application: PolicyApplication.hiv,
      locationId: 1,
      head: PolicyInsureeDraft(
        chfId: 'TARV1',
        genderId: 'F',
        dateOfBirth: DateTime(1990),
      ),
    );
    await expectLater(
      repository.familyForHead('TARV1'),
      throwsA(isA<PolicyRecordNotFound>()),
    );
    await repository.createFamily(family, clientMutationId: 'f');
    final reference = await repository.familyForHead('TARV1');
    expect(await repository.insureeUuid('TARV1'), isNotEmpty);

    await repository.createPolicy(
      PolicyDraft(
        familyId: reference.id,
        enrolmentDate: DateTime(2026),
        startDate: DateTime(2026),
        expiryDate: DateTime(2026, 12, 31),
        value: 1000,
        productId: 1,
        officerId: 1,
      ),
      application: PolicyApplication.hiv,
      familyId: reference.id,
      clientMutationId: 'p',
    );
    expect(await repository.lastPolicyUuid(reference.uuid), isNotEmpty);
  });

  test('demo renewals are deleted, never renewed', () async {
    final renewals = container.read(policyRenewalRepositoryProvider);
    final listed = await renewals.fetchRenewals();
    await renewals.deleteRenewalById(listed.single.id);
    expect(await renewals.fetchRenewals(), isEmpty);
    expect(
      await renewals.checkReceipt(receiptNo: 'R', chfId: '1'),
      ReceiptCheck.accepted,
    );
  });

  test('demo commission rows use the keys the report screen renders', () async {
    final rows = await container
        .read(reportRepositoryProvider)
        .commission(
          officer: 'OFF-1',
          month: 1,
          year: 2026,
          product: 'CSU1',
          payer: '',
          paid: true,
        );
    expect(rows.single.keys, containsAll(['commission', 'amount']));
  });
}
