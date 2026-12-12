import 'package:openimis_claim_policy_app/feature/policies/models/offline_policy_enrollment.dart';
import 'package:openimis_claim_policy_app/feature/policies/models/policy_enrollment.dart';
import 'package:openimis_claim_policy_app/feature/policies/models/policy_master_data.dart';
import 'package:openimis_claim_policy_app/feature/policies/models/policy_renewal.dart';
import 'package:openimis_claim_policy_app/feature/policies/repositories/policy_enrollment_repository.dart';
import 'package:openimis_claim_policy_app/feature/policies/repositories/policy_renewal_repository.dart';
import 'package:openimis_claim_policy_app/feature/shared/models/csu_master_data.dart';

/// Records every server call of the upload, in order.
class FakePolicyRemote implements PolicyEnrollmentRepository {
  FakePolicyRemote({
    Map<String, FamilyServerReference>? families,
    this.knownInsurees = const {},
  }) : families = families ?? {};

  final Map<String, FamilyServerReference> families;
  final Map<String, String> knownInsurees;
  final calls = <String>[];
  final createdFamilies = <PolicyFamilyDraft>[];
  final createdInsurees = <PolicyInsureeDraft>[];
  final updatedInsurees = <(PolicyInsureeDraft, String)>[];
  final createdPolicies = <(PolicyDraft, PolicyApplication, int)>[];
  final createdPremiums = <(PolicyPremiumDraft, PolicyApplication, String)>[];
  final succeeded = <String>{};

  /// Mutation IDs whose MutationLog reports an error.
  final failing = <String>{};
  Duration createFamilyDelay = Duration.zero;

  @override
  Future<FamilyServerReference> familyForHead(String chfId) async {
    calls.add('GetFamily $chfId');
    final family = families[chfId];
    if (family == null) {
      throw PolicyRecordNotFound("No beneficiary found with MPI: '$chfId'");
    }
    return family;
  }

  @override
  Future<EnrollmentMutationResult> createFamily(
    PolicyFamilyDraft family, {
    required String clientMutationId,
  }) async {
    calls.add('CreateFamily');
    await Future<void>.delayed(createFamilyDelay);
    createdFamilies.add(family);
    families[family.head.normalizedChfId] = const FamilyServerReference(
      id: 77,
      uuid: 'new-family',
    );
    return EnrollmentMutationResult(clientMutationId: clientMutationId);
  }

  @override
  Future<String> insureeUuid(String chfId) async {
    calls.add('GetInsureeInquire $chfId');
    final uuid = knownInsurees[chfId];
    if (uuid == null) throw PolicyRecordNotFound('none');
    return uuid;
  }

  @override
  Future<EnrollmentMutationResult> createInsuree(
    PolicyInsureeDraft insuree, {
    required int familyId,
    required String clientMutationId,
  }) async {
    calls.add('CreateInsuree ${insuree.chfId}');
    createdInsurees.add(insuree);
    return EnrollmentMutationResult(clientMutationId: clientMutationId);
  }

  @override
  Future<EnrollmentMutationResult> updateInsuree(
    PolicyInsureeDraft insuree, {
    required String clientMutationId,
    String? uuid,
    int? familyId,
  }) async {
    calls.add('UpdateInsuree ${insuree.chfId}');
    updatedInsurees.add((insuree, uuid ?? insuree.uuid ?? ''));
    return EnrollmentMutationResult(clientMutationId: clientMutationId);
  }

  @override
  Future<EnrollmentMutationResult> createPolicy(
    PolicyDraft policy, {
    required PolicyApplication application,
    required int familyId,
    required String clientMutationId,
  }) async {
    calls.add('CreatePolicy');
    createdPolicies.add((policy, application, familyId));
    return EnrollmentMutationResult(clientMutationId: clientMutationId);
  }

  @override
  Future<String> lastPolicyUuid(String familyUuid) async {
    calls.add('GetPolicy $familyUuid');
    return 'policy-uuid';
  }

  @override
  Future<EnrollmentMutationResult> createPremium(
    PolicyPremiumDraft premium, {
    required PolicyApplication application,
    required String policyUuid,
    required String clientMutationId,
  }) async {
    calls.add('CreatePremium');
    createdPremiums.add((premium, application, policyUuid));
    return EnrollmentMutationResult(clientMutationId: clientMutationId);
  }

  @override
  Future<MutationLogResult?> mutationStatus(String clientMutationId) async =>
      succeeded.contains(clientMutationId)
      ? const MutationLogResult(status: 2)
      : null;

  @override
  Future<MutationLogResult> waitForMutation(
    String clientMutationId, {
    Duration timeout = const Duration(minutes: 5),
    Duration interval = const Duration(milliseconds: 1500),
    String? message,
  }) async {
    if (failing.any(clientMutationId.endsWith)) {
      throw PolicyMutationException('$message:\n - rejected');
    }
    succeeded.add(clientMutationId);
    return const MutationLogResult(status: 2);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class FakeRenewalRemote implements PolicyRenewalRepository {
  final deleted = <String>[];
  List<PolicyRenewal> renewals = const [
    PolicyRenewal(id: 5, uuid: 'renewal-5', chfId: '111'),
  ];

  @override
  Future<List<PolicyRenewal>> fetchRenewals() async => renewals;

  @override
  Future<void> deleteRenewal(String uuid) async => deleted.add(uuid);

  @override
  Future<void> deleteRenewalById(int id) async {
    final renewal = renewals.where((item) => item.id == id).firstOrNull;
    if (renewal == null) {
      throw PolicyRecordNotFound("Renewal with id '$id' doesn't exists");
    }
    deleted.add(renewal.uuid);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

PolicyMasterData policyMasterData({
  List<Map<String, Object?>> products = const [],
  List<Map<String, Object?>> programs = const [],
  List<Map<String, Object?>> locations = const [],
  List<Map<String, Object?>> officers = const [],
  List<Map<String, Object?>> phoneDefaults = const [],
  List<Map<String, Object?>> cheques = const [],
}) => PolicyMasterData(
  CsuMasterData.fromJson({
    for (final key in CsuMasterData.requiredSections) key: <Object>[],
    'products': products,
    'programs': programs,
    'locations': locations,
    'officers': officers,
    'phoneDefaults': phoneDefaults,
    'cheques': cheques,
  }),
);

PolicyPremiumDraft premium({
  int id = 1,
  num amount = 5000,
  String receipt = 'R1',
}) => PolicyPremiumDraft(
  localId: id,
  amount: amount,
  receipt: receipt,
  payDate: DateTime(2026, 2, 1),
  payType: 'C',
);

PolicyDraft policyDraft({
  int productId = 5,
  List<PolicyPremiumDraft>? premiums,
  DateTime? expiry,
}) => PolicyDraft(
  familyId: 0,
  enrolmentDate: DateTime(2026, 1, 15),
  startDate: DateTime(2026, 1, 15),
  expiryDate: expiry ?? DateTime(2027, 1, 14),
  value: 5000,
  productId: productId,
  officerId: 6,
  productCode: 'CSU01',
  premiums: premiums ?? [premium()],
);

OfflinePolicyEnrollment enrollment(
  String id, {
  PolicyApplication application = PolicyApplication.csu,
  String head = '123456',
  List<PolicyInsureeDraft> members = const [],
  List<PolicyDraft>? policies,
}) => OfflinePolicyEnrollment(
  id: id,
  family: PolicyFamilyDraft(
    application: application,
    locationId: 8,
    head: PolicyInsureeDraft(
      chfId: head,
      isHead: true,
      lastName: application == PolicyApplication.hiv ? ' ' : '',
      otherNames: application == PolicyApplication.hiv ? ' ' : '',
      genderId: application == PolicyApplication.hiv ? 'F' : '',
      dateOfBirth: application == PolicyApplication.hiv
          ? DateTime(1990, 4, 12)
          : null,
    ),
  ),
  members: members,
  policies: policies ?? [policyDraft()],
  createdAt: DateTime.utc(2026),
);
