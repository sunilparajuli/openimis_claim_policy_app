import 'package:openimis_claim_policy_app/core/utils/insuree_number.dart';

enum PolicyApplication { csu, hiv }

/// Marker used by the CSU HIV Android application and backend rules to
/// distinguish HIV enrolments from general CSU beneficiaries.
const hivInsureeMarkerEmail = 'newhivuser_XM7dw70J0M3N@gmail.com';

/// Name stored for anonymous HIV beneficiaries (APK `StringUtils.SPACE`).
const hivAnonymousName = ' ';

/// Local policy status values (openIMIS `PolicyStatus`).
abstract final class PolicyStatusCode {
  static const idle = 1;
  static const active = 2;
  static const suspended = 4;
  static const expired = 8;
  static const ready = 16;
}

class PolicyInsureeDraft {
  const PolicyInsureeDraft({
    required this.chfId,
    this.lastName = '',
    this.otherNames = '',
    this.genderId = '',
    this.dateOfBirth,
    this.uuid,
    this.familyId,
    this.isHead = false,
    this.identificationNumber,
    this.identificationTypeId,
    this.maritalStatus,
    this.phone,
    this.email,
    this.cardIssued = false,
    this.relationshipId,
    this.professionId,
    this.educationId,
    this.healthFacilityId,
    this.currentAddress,
    this.currentVillageId,
    this.geolocation,
    this.photoFilename,
    this.photoBase64,
    this.photoPath,
  });

  final String chfId;
  final String lastName;
  final String otherNames;

  /// Gender code; empty when the form hides gender (CSU).
  final String genderId;

  /// Null when the form hides the date of birth (CSU).
  final DateTime? dateOfBirth;
  final String? uuid;
  final int? familyId;
  final bool isHead;
  final String? identificationNumber;
  final String? identificationTypeId;
  final String? maritalStatus;
  final String? phone;
  final String? email;
  final bool cardIssued;
  final int? relationshipId;
  final int? professionId;
  final int? educationId;
  final int? healthFacilityId;
  final String? currentAddress;
  final int? currentVillageId;
  final String? geolocation;
  final String? photoFilename;

  /// Photo bytes as base64. Present while editing and just before upload;
  /// the offline queue stores the photo as a file ([photoPath]) instead, so
  /// queue rows stay small.
  final String? photoBase64;

  /// Local file holding the photo while the record waits in the offline queue.
  final String? photoPath;

  bool get hasPhoto => _present(photoBase64) || _present(photoPath);

  String get displayName => '$otherNames $lastName'.trim();

  /// Copy with the photo storage replaced (filename is kept).
  PolicyInsureeDraft withPhoto({String? base64, String? path}) =>
      copyWith(photoBase64: base64, photoPath: path, replacePhoto: true);

  PolicyInsureeDraft withDemographics({
    required String genderId,
    required DateTime dateOfBirth,
  }) => copyWith(genderId: genderId, dateOfBirth: dateOfBirth);

  PolicyInsureeDraft copyWith({
    String? chfId,
    String? genderId,
    DateTime? dateOfBirth,
    bool? isHead,
    int? relationshipId,
    bool clearRelationship = false,
    String? photoBase64,
    String? photoPath,
    bool replacePhoto = false,
  }) => PolicyInsureeDraft(
    chfId: chfId ?? this.chfId,
    lastName: lastName,
    otherNames: otherNames,
    genderId: genderId ?? this.genderId,
    dateOfBirth: dateOfBirth ?? this.dateOfBirth,
    uuid: uuid,
    familyId: familyId,
    isHead: isHead ?? this.isHead,
    identificationNumber: identificationNumber,
    identificationTypeId: identificationTypeId,
    maritalStatus: maritalStatus,
    phone: phone,
    email: email,
    cardIssued: cardIssued,
    relationshipId: clearRelationship
        ? null
        : relationshipId ?? this.relationshipId,
    professionId: professionId,
    educationId: educationId,
    healthFacilityId: healthFacilityId,
    currentAddress: currentAddress,
    currentVillageId: currentVillageId,
    geolocation: geolocation,
    photoFilename: photoFilename,
    photoBase64: replacePhoto ? photoBase64 : this.photoBase64,
    photoPath: replacePhoto ? photoPath : this.photoPath,
  );

  Map<String, dynamic> toJson() => {
    'chfId': chfId,
    'lastName': lastName,
    'otherNames': otherNames,
    'genderId': genderId,
    'dateOfBirth': dateOfBirth?.toIso8601String(),
    'uuid': uuid,
    'familyId': familyId,
    'isHead': isHead,
    'identificationNumber': identificationNumber,
    'identificationTypeId': identificationTypeId,
    'maritalStatus': maritalStatus,
    'phone': phone,
    'email': email,
    'cardIssued': cardIssued,
    'relationshipId': relationshipId,
    'professionId': professionId,
    'educationId': educationId,
    'healthFacilityId': healthFacilityId,
    'currentAddress': currentAddress,
    'currentVillageId': currentVillageId,
    'geolocation': geolocation,
    'photoFilename': photoFilename,
    'photoBase64': photoBase64,
    'photoPath': photoPath,
  };

  factory PolicyInsureeDraft.fromJson(Map<String, dynamic> json) =>
      PolicyInsureeDraft(
        chfId: json['chfId']?.toString() ?? '',
        lastName: json['lastName']?.toString() ?? '',
        otherNames: json['otherNames']?.toString() ?? '',
        genderId: json['genderId']?.toString() ?? '',
        dateOfBirth: _dateOrNull(json['dateOfBirth']),
        uuid: json['uuid']?.toString(),
        familyId: _int(json['familyId']),
        isHead: json['isHead'] == true,
        identificationNumber: json['identificationNumber']?.toString(),
        identificationTypeId: json['identificationTypeId']?.toString(),
        maritalStatus: json['maritalStatus']?.toString(),
        phone: json['phone']?.toString(),
        email: json['email']?.toString(),
        cardIssued: json['cardIssued'] == true,
        relationshipId: _int(json['relationshipId']),
        professionId: _int(json['professionId']),
        educationId: _int(json['educationId']),
        healthFacilityId: _int(json['healthFacilityId']),
        currentAddress: json['currentAddress']?.toString(),
        currentVillageId: _int(json['currentVillageId']),
        geolocation: json['geolocation']?.toString(),
        photoFilename: json['photoFilename']?.toString(),
        photoBase64: json['photoBase64']?.toString(),
        photoPath: json['photoPath']?.toString(),
      );

  /// Trimmed insurance number (the APK compares `Trim(CHFID)`).
  String get normalizedChfId => InsureeNumber.normalize(chfId);
}

class PolicyFamilyDraft {
  const PolicyFamilyDraft({
    required this.application,
    required this.locationId,
    required this.head,
    this.regionId,
    this.districtId,
    this.wardId,
    this.poverty = false,
    this.familyTypeId,
    this.address,
    this.ethnicity,
    this.confirmationNumber,
    this.confirmationTypeId,
    this.isOffline = true,
  });

  final PolicyApplication application;

  /// Village ID (`ddlVillage`), sent as the family location.
  final int locationId;
  final int? regionId;
  final int? districtId;
  final int? wardId;
  final PolicyInsureeDraft head;
  final bool poverty;
  final String? familyTypeId;
  final String? address;
  final String? ethnicity;
  final String? confirmationNumber;
  final String? confirmationTypeId;
  final bool isOffline;

  PolicyFamilyDraft withHead(PolicyInsureeDraft value) => copyWith(head: value);

  PolicyFamilyDraft copyWith({
    PolicyInsureeDraft? head,
    int? locationId,
    int? regionId,
    int? districtId,
    int? wardId,
  }) => PolicyFamilyDraft(
    application: application,
    locationId: locationId ?? this.locationId,
    regionId: regionId ?? this.regionId,
    districtId: districtId ?? this.districtId,
    wardId: wardId ?? this.wardId,
    head: head ?? this.head,
    poverty: poverty,
    familyTypeId: familyTypeId,
    address: address,
    ethnicity: ethnicity,
    confirmationNumber: confirmationNumber,
    confirmationTypeId: confirmationTypeId,
    isOffline: isOffline,
  );

  Map<String, dynamic> toJson() => {
    'application': application.name,
    'locationId': locationId,
    'regionId': regionId,
    'districtId': districtId,
    'wardId': wardId,
    'head': head.toJson(),
    'poverty': poverty,
    'familyTypeId': familyTypeId,
    'address': address,
    'ethnicity': ethnicity,
    'confirmationNumber': confirmationNumber,
    'confirmationTypeId': confirmationTypeId,
    'isOffline': isOffline,
  };

  factory PolicyFamilyDraft.fromJson(Map<String, dynamic> json) =>
      PolicyFamilyDraft(
        application: PolicyApplication.values.firstWhere(
          (value) => value.name == json['application'],
          orElse: () => PolicyApplication.csu,
        ),
        locationId: _int(json['locationId']) ?? 0,
        regionId: _int(json['regionId']),
        districtId: _int(json['districtId']),
        wardId: _int(json['wardId']),
        head: PolicyInsureeDraft.fromJson(
          Map<String, dynamic>.from(json['head'] as Map),
        ),
        poverty: json['poverty'] == true,
        familyTypeId: json['familyTypeId']?.toString(),
        address: json['address']?.toString(),
        ethnicity: json['ethnicity']?.toString(),
        confirmationNumber: json['confirmationNumber']?.toString(),
        confirmationTypeId: json['confirmationTypeId']?.toString(),
        isOffline: json['isOffline'] != false,
      );
}

/// Contribution entered on the APK `Premium.html` form.
class PolicyPremiumDraft {
  const PolicyPremiumDraft({
    required this.localId,
    required this.amount,
    required this.receipt,
    required this.payDate,
    required this.payType,
    this.isPhotoFee = false,
    this.payerId,
  });

  /// Local premium ID (APK `PremiumId`, sent as `id` by the VIH APK).
  final int localId;
  final num amount;
  final String receipt;
  final DateTime payDate;

  /// `C` cash, `M` mobile phone, `B` bank transfer.
  final String payType;
  final bool isPhotoFee;

  /// Optional; kept locally only (the APK does not send it).
  final int? payerId;

  Map<String, dynamic> toJson() => {
    'localId': localId,
    'amount': amount,
    'receipt': receipt,
    'payDate': payDate.toIso8601String(),
    'payType': payType,
    'isPhotoFee': isPhotoFee,
    'payerId': payerId,
  };

  factory PolicyPremiumDraft.fromJson(Map<String, dynamic> json) =>
      PolicyPremiumDraft(
        localId: _int(json['localId']) ?? 0,
        amount: num.tryParse(json['amount']?.toString() ?? '') ?? 0,
        receipt: json['receipt']?.toString() ?? '',
        payDate: _dateOrNull(json['payDate']) ?? DateTime(1970),
        payType: json['payType']?.toString() ?? '',
        isPhotoFee: json['isPhotoFee'] == true,
        payerId: _int(json['payerId']),
      );
}

class PolicyDraft {
  const PolicyDraft({
    required this.familyId,
    required this.enrolmentDate,
    required this.startDate,
    required this.expiryDate,
    required this.value,
    required this.productId,
    required this.officerId,
    this.productCode,
    this.productName,
    this.policyNumber,
    this.pregnancyAge,
    this.isChequeSante = false,
    this.hasCycle = false,
    this.status = PolicyStatusCode.idle,
    this.effectiveDate,
    this.premiums = const [],
  });

  /// Server family ID; 0 while the enrolment is local.
  final int familyId;
  final DateTime enrolmentDate;
  final DateTime startDate;
  final DateTime expiryDate;
  final num value;
  final int productId;
  final int officerId;
  final String? productCode;
  final String? productName;
  final String? policyNumber;
  final int? pregnancyAge;
  final bool isChequeSante;
  final bool hasCycle;

  /// Local status set by the premium form (not sent; the APK never sends it).
  final int status;
  final DateTime? effectiveDate;
  final List<PolicyPremiumDraft> premiums;

  num get contribution => premiums
      .where((premium) => !premium.isPhotoFee)
      .fold<num>(0, (sum, premium) => sum + premium.amount);

  /// APK `getSumPrem`: every premium, photo fees included.
  num get premiumTotal =>
      premiums.fold<num>(0, (sum, premium) => sum + premium.amount);

  PolicyDraft withFamilyId(int value) => copyWith(familyId: value);

  PolicyDraft copyWith({
    int? familyId,
    DateTime? expiryDate,
    int? status,
    DateTime? effectiveDate,
    List<PolicyPremiumDraft>? premiums,
  }) => PolicyDraft(
    familyId: familyId ?? this.familyId,
    enrolmentDate: enrolmentDate,
    startDate: startDate,
    expiryDate: expiryDate ?? this.expiryDate,
    value: value,
    productId: productId,
    officerId: officerId,
    productCode: productCode,
    productName: productName,
    policyNumber: policyNumber,
    pregnancyAge: pregnancyAge,
    isChequeSante: isChequeSante,
    hasCycle: hasCycle,
    status: status ?? this.status,
    effectiveDate: effectiveDate ?? this.effectiveDate,
    premiums: premiums ?? this.premiums,
  );

  Map<String, dynamic> toJson() => {
    'familyId': familyId,
    'enrolmentDate': enrolmentDate.toIso8601String(),
    'startDate': startDate.toIso8601String(),
    'expiryDate': expiryDate.toIso8601String(),
    'value': value,
    'productId': productId,
    'officerId': officerId,
    'productCode': productCode,
    'productName': productName,
    'policyNumber': policyNumber,
    'pregnancyAge': pregnancyAge,
    'isChequeSante': isChequeSante,
    'hasCycle': hasCycle,
    'status': status,
    'effectiveDate': effectiveDate?.toIso8601String(),
    'premiums': premiums.map((premium) => premium.toJson()).toList(),
  };

  factory PolicyDraft.fromJson(Map<String, dynamic> json) => PolicyDraft(
    familyId: _int(json['familyId']) ?? 0,
    enrolmentDate: _dateOrNull(json['enrolmentDate']) ?? DateTime(1970),
    startDate: _dateOrNull(json['startDate']) ?? DateTime(1970),
    expiryDate: _dateOrNull(json['expiryDate']) ?? DateTime(1970),
    value: num.tryParse(json['value']?.toString() ?? '') ?? 0,
    productId: _int(json['productId']) ?? 0,
    officerId: _int(json['officerId']) ?? 0,
    productCode: json['productCode']?.toString(),
    productName: json['productName']?.toString(),
    policyNumber: json['policyNumber']?.toString(),
    pregnancyAge: _int(json['pregnancyAge']),
    isChequeSante: json['isChequeSante'] == true,
    hasCycle: json['hasCycle'] == true,
    status: _int(json['status']) ?? PolicyStatusCode.idle,
    effectiveDate: _dateOrNull(json['effectiveDate']),
    premiums: (json['premiums'] as List? ?? const [])
        .whereType<Map>()
        .map(
          (item) =>
              PolicyPremiumDraft.fromJson(Map<String, dynamic>.from(item)),
        )
        .toList(growable: false),
  );
}

/// `yyyy-MM-dd`, the format of the APK's GraphQL `Date` scalar.
String policyDate(DateTime value) {
  final y = value.year.toString().padLeft(4, '0');
  final m = value.month.toString().padLeft(2, '0');
  final d = value.day.toString().padLeft(2, '0');
  return '$y-$m-$d';
}

bool _present(String? value) => value?.trim().isNotEmpty == true;

int? _int(Object? value) {
  if (value is num) return value.toInt();
  return int.tryParse(value?.toString() ?? '');
}

DateTime? _dateOrNull(Object? value) {
  final text = value?.toString();
  if (text == null || text.isEmpty || text == 'null') return null;
  return DateTime.tryParse(text);
}
