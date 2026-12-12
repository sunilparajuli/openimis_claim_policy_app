import 'package:openimis_claim_policy_app/feature/policies/models/policy_enrollment.dart';

/// A locally entered family (APK `tblFamilies` + `tblInsuree` + `tblPolicy` +
/// `tblPremium` rows of one family) waiting for upload.
class OfflinePolicyEnrollment {
  /// Version of the JSON stored in the offline queue.
  ///
  /// * 1: photos inline as base64 (pre photo-files).
  /// * 2: photos stored as files, referenced by `photoPath`.
  /// * 3: APK parity: optional insuree names/DOB/gender, family location
  ///   cascade (`regionId`, `districtId`, `wardId`), policy `premiums`,
  ///   `hasCycle`, local `status`/`effectiveDate`, `productName`.
  ///
  /// Bump this when the stored shape changes and add a migration in
  /// `PolicyEnrollmentDatabase._migrate`.
  static const currentSchemaVersion = 3;

  const OfflinePolicyEnrollment({
    required this.id,
    required this.family,
    required this.members,
    required this.policies,
    required this.createdAt,
  });

  final String id;
  final PolicyFamilyDraft family;

  /// Members other than the head.
  final List<PolicyInsureeDraft> members;
  final List<PolicyDraft> policies;
  final DateTime createdAt;

  PolicyApplication get application => family.application;

  /// Head first, then members (APK `ORDER BY isHead DESC, InsureeId ASC`).
  List<PolicyInsureeDraft> get insurees => [family.head, ...members];

  Iterable<PolicyPremiumDraft> get premiums =>
      policies.expand((policy) => policy.premiums);

  OfflinePolicyEnrollment withMember(PolicyInsureeDraft member) {
    final normalized = member.normalizedChfId;
    if (insurees.any((current) => current.normalizedChfId == normalized)) {
      throw const FormatException(
        'Member with this Insuree number already exists',
      );
    }
    return copyWith(members: List.unmodifiable([...members, member]));
  }

  OfflinePolicyEnrollment withoutMember(int index) =>
      copyWith(members: List.unmodifiable([...members]..removeAt(index)));

  OfflinePolicyEnrollment withPolicy(PolicyDraft policy, {int? replace}) {
    final next = [...policies];
    if (replace == null) {
      next.add(policy);
    } else {
      next[replace] = policy;
    }
    return copyWith(policies: List.unmodifiable(next));
  }

  OfflinePolicyEnrollment withoutPolicy(int index) =>
      copyWith(policies: List.unmodifiable([...policies]..removeAt(index)));

  /// Next local premium ID (APK `getNextAvailablePremiumId`).
  int get nextPremiumId =>
      premiums.fold<int>(
        0,
        (max, item) => item.localId > max ? item.localId : max,
      ) +
      1;

  OfflinePolicyEnrollment copyWith({
    PolicyFamilyDraft? family,
    List<PolicyInsureeDraft>? members,
    List<PolicyDraft>? policies,
  }) => OfflinePolicyEnrollment(
    id: id,
    family: family ?? this.family,
    members: members ?? this.members,
    policies: policies ?? this.policies,
    createdAt: createdAt,
  );

  /// Reads the schema version of a stored payload (missing means 1).
  static int schemaVersionOf(Map<String, dynamic> json) =>
      int.tryParse(json['schemaVersion']?.toString() ?? '') ?? 1;

  Map<String, dynamic> toJson() => {
    'schemaVersion': currentSchemaVersion,
    'id': id,
    'family': family.toJson(),
    'members': members.map((member) => member.toJson()).toList(),
    'policies': policies.map((policy) => policy.toJson()).toList(),
    'createdAt': createdAt.toUtc().toIso8601String(),
  };

  factory OfflinePolicyEnrollment.fromJson(Map<String, dynamic> json) =>
      OfflinePolicyEnrollment(
        id: json['id'].toString(),
        family: PolicyFamilyDraft.fromJson(
          Map<String, dynamic>.from(json['family'] as Map),
        ),
        members: (json['members'] as List? ?? const [])
            .map(
              (item) => PolicyInsureeDraft.fromJson(
                Map<String, dynamic>.from(item as Map),
              ),
            )
            .toList(growable: false),
        policies: (json['policies'] as List? ?? const [])
            .map(
              (item) =>
                  PolicyDraft.fromJson(Map<String, dynamic>.from(item as Map)),
            )
            .toList(growable: false),
        createdAt:
            DateTime.tryParse(json['createdAt']?.toString() ?? '') ??
            DateTime.fromMillisecondsSinceEpoch(0),
      );
}
