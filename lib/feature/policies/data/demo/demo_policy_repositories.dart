import 'package:flutter_riverpod/misc.dart';
import 'package:openimis_claim_policy_app/feature/insuree/models/insuree_model.dart';
import 'package:openimis_claim_policy_app/feature/insuree/repositories/insuree_repository.dart';
import 'package:openimis_claim_policy_app/feature/policies/models/policy_enrollment.dart';
import 'package:openimis_claim_policy_app/feature/policies/models/policy_renewal.dart';
import 'package:openimis_claim_policy_app/feature/policies/repositories/policy_enrollment_repository.dart';
import 'package:openimis_claim_policy_app/feature/policies/repositories/policy_renewal_repository.dart';
import 'package:openimis_claim_policy_app/feature/policies/repositories/report_repository.dart';

/// Demo-mode replacements for the policies and insuree repositories.
///
/// They return app models directly, so they keep working when the server
/// contract changes (unlike HTTP-level mocks, which must copy every response
/// shape). Installed by `sharedMain` when `AppDataMode.demo` is selected.
List<Override> demoPolicyRepositoryOverrides() => [
  policyEnrollmentRepositoryProvider.overrideWith(
    (ref) => DemoPolicyEnrollmentRepository(),
  ),
  insureeRepositoryProvider.overrideWith((ref) => DemoInsureeRepository()),
  policyRenewalRepositoryProvider.overrideWith(
    (ref) => DemoPolicyRenewalRepository(),
  ),
  reportRepositoryProvider.overrideWith((ref) => DemoReportRepository()),
];

Never _unsupported(Invocation invocation) => throw UnsupportedError(
  'Demo repository does not implement ${invocation.memberName}.',
);

class DemoPolicyEnrollmentRepository implements PolicyEnrollmentRepository {
  final _families = <String, FamilyServerReference>{};
  final _insurees = <String, String>{};
  final _policies = <String, List<String>>{};
  var _nextId = 1000;

  FamilyServerReference _newFamily() {
    final id = _nextId++;
    return FamilyServerReference(
      id: id,
      uuid: 'demo-family-$id',
      headDateOfBirth: DateTime(1990, 4, 12),
    );
  }

  @override
  Future<EnrollmentMutationResult> createFamily(
    PolicyFamilyDraft family, {
    required String clientMutationId,
  }) async {
    final chfId = family.head.normalizedChfId;
    _families[chfId] = _newFamily();
    _insurees[chfId] = 'demo-insuree-$chfId';
    return EnrollmentMutationResult(clientMutationId: clientMutationId);
  }

  @override
  Future<EnrollmentMutationResult> createInsuree(
    PolicyInsureeDraft insuree, {
    required int familyId,
    required String clientMutationId,
  }) async {
    _insurees[insuree.normalizedChfId] = 'demo-insuree-${insuree.chfId}';
    return EnrollmentMutationResult(clientMutationId: clientMutationId);
  }

  @override
  Future<EnrollmentMutationResult> updateInsuree(
    PolicyInsureeDraft insuree, {
    required String clientMutationId,
    String? uuid,
    int? familyId,
  }) async => EnrollmentMutationResult(clientMutationId: clientMutationId);

  @override
  Future<EnrollmentMutationResult> createPolicy(
    PolicyDraft policy, {
    required PolicyApplication application,
    required int familyId,
    required String clientMutationId,
  }) async {
    final family = _families.values
        .where((value) => value.id == familyId)
        .firstOrNull;
    if (family != null) {
      _policies
          .putIfAbsent(family.uuid, () => [])
          .add('demo-policy-${_nextId++}');
    }
    return EnrollmentMutationResult(clientMutationId: clientMutationId);
  }

  @override
  Future<EnrollmentMutationResult> createPremium(
    PolicyPremiumDraft premium, {
    required PolicyApplication application,
    required String policyUuid,
    required String clientMutationId,
  }) async => EnrollmentMutationResult(clientMutationId: clientMutationId);

  @override
  Future<String> lastPolicyUuid(String familyUuid) async {
    final policies = _policies[familyUuid];
    if (policies == null || policies.isEmpty) {
      throw PolicyRecordNotFound(
        "No policy found with family uuid: '$familyUuid'",
      );
    }
    return policies.last;
  }

  @override
  Future<String> insureeUuid(String chfId) async {
    final uuid = _insurees[chfId];
    if (uuid == null) {
      throw PolicyRecordNotFound("No insuree found with MPI: '$chfId'");
    }
    return uuid;
  }

  /// Demo mutations always succeed immediately; returning null lets the
  /// upload send each mutation once.
  @override
  Future<MutationLogResult?> mutationStatus(String clientMutationId) async =>
      null;

  @override
  Future<MutationLogResult> waitForMutation(
    String clientMutationId, {
    Duration timeout = const Duration(minutes: 5),
    Duration interval = const Duration(milliseconds: 1500),
    String? message,
  }) async => const MutationLogResult(status: 2);

  /// CSU heads (digits only) are treated as families already registered on
  /// the demo server, as the CSU APK requires; HIV heads exist once created.
  @override
  Future<FamilyServerReference> familyForHead(String chfId) async {
    final existing = _families[chfId];
    if (existing != null) return existing;
    if (RegExp(r'^\d+$').hasMatch(chfId)) {
      return _families[chfId] = _newFamily();
    }
    throw PolicyRecordNotFound("No beneficiary found with MPI: '$chfId'");
  }

  @override
  Future<int> familyIdForHead(String chfId) async =>
      (await familyForHead(chfId)).id;

  @override
  Future<PolicyInsureeDraft> insureeForEdit(String chfId) async =>
      PolicyInsureeDraft(
        uuid: 'demo-insuree-$chfId',
        chfId: chfId,
        lastName: 'Demo',
        otherNames: 'Beneficiary',
        genderId: 'F',
        dateOfBirth: DateTime(1990, 4, 12),
      );

  @override
  dynamic noSuchMethod(Invocation invocation) => _unsupported(invocation);
}

class DemoInsureeRepository implements InsureeRepository {
  @override
  Future<Insuree?> getInsureeByChfId(String chfId) async {
    if (chfId.toUpperCase().contains('UNKNOWN')) return null;
    return Insuree(
      chfId: chfId,
      fullName: 'Demo Beneficiary',
      gender: 'F',
      dob: '1990-04-12',
      healthFacilityName: 'Demo Health Centre',
      policies: [
        InsureePolicy(
          code: 'CSU01',
          name: 'CSU Standard',
          status: 'ACTIVE',
          expiryDate: '${DateTime.now().year + 1}-12-31',
          ceilingOp: 150000,
          ceilingIp: 300000,
          totalVisitsLeft: 4,
          totalConsultationsLeft: 6,
        ),
      ],
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => _unsupported(invocation);
}

class DemoPolicyRenewalRepository implements PolicyRenewalRepository {
  final _deleted = <String>{};

  @override
  Future<List<PolicyRenewal>> fetchRenewals() async => [
    for (final renewal in [
      PolicyRenewal(
        id: 1,
        uuid: 'demo-renewal-1',
        chfId: '123456789',
        officerCode: 'DEMO-OFFICER',
        lastName: 'Demo',
        otherNames: 'Beneficiary',
        productCode: 'CSU01',
        productName: 'CSU Standard',
        villageName: 'Demo Village',
        renewalPromptDate: DateTime.now(),
      ),
    ])
      if (!_deleted.contains(renewal.uuid)) renewal,
  ];

  @override
  Future<void> deleteRenewal(String uuid) async => _deleted.add(uuid);

  @override
  Future<void> deleteRenewalById(int id) async {
    final renewal = (await fetchRenewals())
        .where((item) => item.id == id)
        .firstOrNull;
    if (renewal == null) {
      throw PolicyRecordNotFound("Renewal with id '$id' doesn't exists");
    }
    _deleted.add(renewal.uuid);
  }

  @override
  Future<ReceiptCheck> checkReceipt({
    required String receiptNo,
    required String chfId,
  }) async => ReceiptCheck.accepted;

  @override
  dynamic noSuchMethod(Invocation invocation) => _unsupported(invocation);
}

class DemoReportRepository implements ReportRepository {
  @override
  Future<Map<String, num>> indicators(
    String officer,
    DateTime from, {
    DateTime? to,
  }) async => to == null
      ? const {
          'active': 1248,
          'expired': 86,
          'idle': 12,
          'suspended': 4,
          'ready': 35,
        }
      : const {'new': 14, 'renewed': 28, 'expired': 6, 'suspended': 2};

  @override
  Future<List<Map<String, dynamic>>> commission({
    required String officer,
    required int month,
    required int year,
    required String product,
    required String payer,
    required bool paid,
  }) async => const [
    // Same keys as the legacy REST rows the commission screen renders.
    {'commission': 252.0, 'amount': 5040.0},
  ];

  @override
  dynamic noSuchMethod(Invocation invocation) => _unsupported(invocation);
}
