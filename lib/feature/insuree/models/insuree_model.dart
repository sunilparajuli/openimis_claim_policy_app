import 'dart:typed_data';

/// Insuree as shown by the Enquire screen of the Cameroon APKs.
///
/// Built from `GetInsureeInquire` (see `data/remote/insuree_dtos.dart`) or,
/// offline, from the local enquiry cache (`tblPolicyInquiry` shape).
class Insuree {
  final String chfId;

  /// `lastName + " " + otherNames`, exactly as the APKs display it.
  final String fullName;
  final String? gender;

  /// ISO date (`yyyy-MM-dd`) as sent by the server.
  final String? dob;

  /// Legacy absolute photo URL (unused by `GetInsureeInquire`).
  final String? photoUrl;
  final String? healthFacilityName;
  final List<InsureePolicy> policies;

  /// Decoded numeric database ID (Claims APK decodes the relay `id`).
  final String? id;
  final String? uuid;
  final String? familyUuid;

  /// `folder/filename` of the server photo, downloadable through
  /// `ApiEndpoints.insureePhoto`.
  final String? photoPath;

  /// Inline photo bytes (`photos.photo` base64) or the downloaded file.
  final Uint8List? photoBytes;

  const Insuree({
    required this.chfId,
    required this.fullName,
    this.gender,
    this.dob,
    this.photoUrl,
    this.healthFacilityName,
    this.policies = const [],
    this.id,
    this.uuid,
    this.familyUuid,
    this.photoPath,
    this.photoBytes,
  });

  InsureePolicy? get activePolicy {
    for (final p in policies) {
      if (p.isActive) return p;
    }
    return policies.isNotEmpty ? policies.first : null;
  }

  /// Policies APK `Enquire`: "Not covered" when there is no policy, or the
  /// only policy has no expiry date.
  bool get isCovered =>
      !(policies.isEmpty ||
          (policies.length == 1 && policies.single.expiryDate == null));

  Insuree copyWith({Uint8List? photoBytes}) => Insuree(
    chfId: chfId,
    fullName: fullName,
    gender: gender,
    dob: dob,
    photoUrl: photoUrl,
    healthFacilityName: healthFacilityName,
    policies: policies,
    id: id,
    uuid: uuid,
    familyUuid: familyUuid,
    photoPath: photoPath,
    photoBytes: photoBytes ?? this.photoBytes,
  );
}

/// Policy status names of the APK `Policy.Status` enum.
abstract final class InsureePolicyStatus {
  static const idle = 'IDLE';
  static const active = 'ACTIVE';
  static const suspended = 'SUSPENDED';
  static const expired = 'EXPIRED';
  static const ready = 'READY';

  /// `FetchInsureeInquire.intAsStatus` (uspAPIGetCoverage values).
  static String fromServer(int? value) => switch (value) {
    1 => idle,
    2 => active,
    4 => suspended,
    16 => ready,
    _ => expired,
  };
}

class InsureePolicy {
  /// Product code.
  final String code;

  /// Product name.
  final String name;

  /// One of [InsureePolicyStatus].
  final String status;

  /// ISO date (`yyyy-MM-dd`).
  final String? expiryDate;
  final String? enrollDate;
  final double? value;

  /// APK `deductibleType`, filled from `product.deductible`. 1/2/3 show a
  /// single deduction/ceiling, 1.1/2.1/3.1 show IP and OP separately.
  final double? deductibleType;
  final double? ceilingOp;
  final double? ceilingIp;
  final double? deductibleOp;
  final double? deductibleIp;
  final int? totalAdmissionsLeft;
  final int? totalVisitsLeft;
  final int? totalConsultationsLeft;
  final int? totalSurgeriesLeft;
  final int? totalDeliveriesLeft;
  final int? totalAntenatalLeft;
  final double? consultationAmountLeft;
  final double? surgeryAmountLeft;
  final double? hospitalizationAmountLeft;
  final double? antenatalAmountLeft;
  final double? deliveryAmountLeft;

  const InsureePolicy({
    required this.code,
    required this.name,
    required this.status,
    this.expiryDate,
    this.enrollDate,
    this.value,
    this.deductibleType,
    this.ceilingOp,
    this.ceilingIp,
    this.deductibleOp,
    this.deductibleIp,
    this.totalAdmissionsLeft,
    this.totalVisitsLeft,
    this.totalConsultationsLeft,
    this.totalSurgeriesLeft,
    this.totalDeliveriesLeft,
    this.totalAntenatalLeft,
    this.consultationAmountLeft,
    this.surgeryAmountLeft,
    this.hospitalizationAmountLeft,
    this.antenatalAmountLeft,
    this.deliveryAmountLeft,
  });

  bool get isActive =>
      status.toUpperCase() == InsureePolicyStatus.active ||
      status.toUpperCase() == InsureePolicyStatus.ready;
}
