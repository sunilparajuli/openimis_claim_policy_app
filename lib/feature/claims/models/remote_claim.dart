/// openIMIS claim status codes as returned by `GetClaims` (APK `Claim.Status`).
enum RemoteClaimStatus {
  rejected(1, 'Rejected'),
  entered(2, 'Entered'),
  checked(4, 'Checked'),
  processed(8, 'Processed'),
  valuated(16, 'Valuated');

  const RemoteClaimStatus(this.code, this.label);

  final int code;
  final String label;

  static RemoteClaimStatus? fromCode(int? code) {
    for (final status in values) {
      if (status.code == code) return status;
    }
    return null;
  }
}

/// One service or item line of a claim retrieved with `GetClaims`.
class RemoteClaimLine {
  const RemoteClaimLine({
    required this.code,
    required this.name,
    required this.price,
    required this.quantityProvided,
    this.quantityApproved,
    this.priceAdjusted,
    this.priceValuated,
    this.explanation,
    this.justification,
    this.packageType,
  });

  final String code;
  final String name;
  final double price;
  final String quantityProvided;
  final String? quantityApproved;
  final String? priceAdjusted;
  final String? priceValuated;
  final String? explanation;
  final String? justification;
  final String? packageType;
}

/// Claim downloaded by Retrieve (`SearchClaimsActivity` -> `ClaimReview`).
class RemoteClaim {
  const RemoteClaim({
    required this.uuid,
    required this.code,
    required this.healthFacilityCode,
    required this.healthFacilityName,
    required this.insureeChfId,
    required this.patientName,
    required this.programName,
    this.programCode,
    this.dateClaimed,
    this.dateFrom,
    this.dateTo,
    this.visitType,
    this.status,
    required this.mainDiagnosis,
    this.secondaryDiagnoses = const [],
    this.claimed,
    this.approved,
    this.adjustment,
    this.explanation,
    this.guaranteeId,
    this.services = const [],
    this.items = const [],
  });

  final String uuid;
  final String code;
  final String healthFacilityCode;
  final String healthFacilityName;
  final String insureeChfId;
  final String patientName;
  final String programName;
  final String? programCode;
  final DateTime? dateClaimed;
  final DateTime? dateFrom;
  final DateTime? dateTo;

  /// `E`, `R` or `O`.
  final String? visitType;
  final RemoteClaimStatus? status;

  /// Diagnosis names (`icd.name`), as the APK review displays them.
  final String mainDiagnosis;
  final List<String> secondaryDiagnoses;
  final double? claimed;
  final double? approved;
  final String? adjustment;
  final String? explanation;
  final String? guaranteeId;
  final List<RemoteClaimLine> services;
  final List<RemoteClaimLine> items;

  /// APK `restoredClaimNoPrefix`: restored claims start with `@`.
  static const restoredPrefix = '@';

  bool get isRestored => code.startsWith(restoredPrefix);
}
