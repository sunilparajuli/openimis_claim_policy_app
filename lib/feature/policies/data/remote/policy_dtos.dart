import 'dart:convert';

import 'package:openimis_claim_policy_app/data/remote/json_read.dart';
import 'package:openimis_claim_policy_app/feature/policies/models/policy_enrollment.dart';
import 'package:openimis_claim_policy_app/feature/policies/models/policy_renewal.dart';

/// Wire-format models for the policies GraphQL responses and mutation
/// inputs, plus the mapping to app models. This file is the only place that
/// knows openIMIS field names for these operations: when the schema changes,
/// update the DTO here and the fixtures in test/fixtures/openimis/.

/// Database ID from `legacyId`, a plain number, or a Relay global ID
/// (`base64("FamilyGQLType:42")`, APK `IdUtils.getIdFromGraphQLString`).
int? graphQLDatabaseId(Object? value) {
  final direct = jsonInt(value);
  if (direct != null) return direct;
  final text = jsonString(value);
  if (text == null) return null;
  try {
    final decoded = utf8.decode(base64.decode(base64.normalize(text)));
    return int.tryParse(decoded.split(':').last);
  } catch (_) {
    return null;
  }
}

/// `{clientMutationId internalId}` returned by every mobile mutation.
class MutationPayloadDto {
  const MutationPayloadDto({this.clientMutationId, this.internalId});

  factory MutationPayloadDto.fromJson(Map<String, dynamic> json) =>
      MutationPayloadDto(
        clientMutationId: jsonString(json['clientMutationId']),
        internalId: jsonInt(json['internalId']),
      );

  final String? clientMutationId;
  final int? internalId;
}

/// openIMIS MutationLog node: status 0 received, 1 error, 2 success.
class MutationLogDto {
  const MutationLogDto({required this.status, this.error});

  /// Returns null when the log is missing or has no readable status.
  static MutationLogDto? fromData(Map<String, dynamic> data) {
    final nodes = relayNodes(data['mutationLogs']);
    if (nodes.isEmpty) return null;
    final status = jsonInt(nodes.first['status']);
    if (status == null) return null;
    return MutationLogDto(
      status: status,
      error: jsonString(nodes.first['error']),
    );
  }

  final int status;
  final String? error;
}

/// Member node of `MobileFamilyByHead` (APK `GetFamily`).
class FamilyMemberDto {
  const FamilyMemberDto({
    this.chfId,
    this.uuid,
    this.head = false,
    this.dob,
    this.genderCode,
  });

  factory FamilyMemberDto.fromJson(Map<String, dynamic> json) =>
      FamilyMemberDto(
        chfId: jsonString(json['chfId']),
        uuid: jsonString(json['uuid']),
        head: jsonBool(json['head']),
        dob: jsonDate(json['dob']),
        genderCode: jsonString(jsonMap(json['gender'])?['code']),
      );

  final String? chfId;
  final String? uuid;
  final bool head;
  final DateTime? dob;
  final String? genderCode;
}

/// Family node of `MobileFamilyByHead` (APK `GetFamily`).
class FamilyRefDto {
  const FamilyRefDto({
    this.legacyId,
    this.globalId,
    this.uuid,
    this.members = const [],
  });

  factory FamilyRefDto.fromJson(Map<String, dynamic> json) => FamilyRefDto(
    legacyId: jsonInt(json['legacyId']),
    globalId: jsonString(json['id']),
    uuid: jsonString(json['uuid']),
    members: relayNodes(
      json['members'],
    ).map(FamilyMemberDto.fromJson).toList(growable: false),
  );

  final int? legacyId;
  final String? globalId;
  final String? uuid;
  final List<FamilyMemberDto> members;

  /// Database ID: `legacyId` when exposed, otherwise decoded from the Relay
  /// global ID.
  int? get databaseId => legacyId ?? legacyIdFromGlobalId(globalId);

  /// Head of family (APK `Family.getHead()`).
  FamilyMemberDto? get head => members.where((m) => m.head).firstOrNull;

  static int? legacyIdFromGlobalId(String? value) => graphQLDatabaseId(value);
}

/// Node of the APK `GetPolicy` query.
class PolicyRefDto {
  const PolicyRefDto({this.policyUuid, this.policyId, this.productCode});

  factory PolicyRefDto.fromJson(Map<String, dynamic> json) => PolicyRefDto(
    policyUuid: jsonString(json['policyUuid']),
    policyId: jsonInt(json['policyId']),
    productCode: jsonString(json['productCode']),
  );

  final String? policyUuid;
  final int? policyId;
  final String? productCode;
}

/// Insuree node from `MobileInsureeForEdit`.
class InsureeForEditDto {
  const InsureeForEditDto({
    this.uuid,
    this.chfId,
    this.lastName,
    this.otherNames,
    this.dob,
    this.head = false,
    this.phone,
    this.email,
    this.cardIssued = false,
    this.genderCode,
    this.familyLegacyId,
  });

  factory InsureeForEditDto.fromJson(Map<String, dynamic> json) =>
      InsureeForEditDto(
        uuid: jsonString(json['uuid']),
        chfId: jsonString(json['chfId']),
        lastName: jsonString(json['lastName']),
        otherNames: jsonString(json['otherNames']),
        dob: jsonDate(json['dob']),
        head: jsonBool(json['head']),
        phone: jsonString(json['phone']),
        email: jsonString(json['email']),
        cardIssued: jsonBool(json['cardIssued']),
        genderCode: jsonString(jsonMap(json['gender'])?['code']),
        familyLegacyId: jsonInt(jsonMap(json['family'])?['legacyId']),
      );

  final String? uuid;
  final String? chfId;
  final String? lastName;
  final String? otherNames;
  final DateTime? dob;
  final bool head;
  final String? phone;
  final String? email;
  final bool cardIssued;
  final String? genderCode;
  final int? familyLegacyId;

  PolicyInsureeDraft toDraft({required String fallbackChfId}) {
    final dateOfBirth = dob;
    if (dateOfBirth == null) {
      throw const FormatException('The insuree has no valid date of birth.');
    }
    return PolicyInsureeDraft(
      uuid: uuid,
      chfId: chfId ?? fallbackChfId,
      lastName: lastName ?? '',
      otherNames: otherNames ?? '',
      genderId: genderCode ?? '',
      dateOfBirth: dateOfBirth,
      familyId: familyLegacyId,
      isHead: head,
      phone: phone,
      email: email,
      cardIssued: cardIssued,
    );
  }
}

/// Node of the APK `GetRenewals` query.
class PolicyRenewalDto {
  static PolicyRenewal? fromJson(Map<String, dynamic> json) {
    final id = graphQLDatabaseId(json['id']);
    final uuid = jsonString(json['uuid']);
    final policy = jsonMap(json['policy']);
    final product = jsonMap(policy?['product']);
    final officer = jsonMap(policy?['officer']);
    final insuree = jsonMap(json['insuree']);
    if (id == null || uuid == null) return null;
    return PolicyRenewal(
      id: id,
      uuid: uuid,
      policyId: graphQLDatabaseId(policy?['id']),
      officerId: graphQLDatabaseId(officer?['id']),
      officerCode: jsonString(officer?['code']),
      chfId: jsonString(insuree?['chfId']) ?? '',
      lastName: jsonString(insuree?['lastName']),
      otherNames: jsonString(insuree?['otherNames']),
      productCode: jsonString(product?['code']),
      productName: jsonString(product?['name']),
      villageName: jsonString(jsonMap(insuree?['currentVillage'])?['name']),
      renewalPromptDate: jsonDate(json['renewalPromptDate']),
      phone: jsonString(insuree?['phone']),
    );
  }
}

/// Mutation inputs built exactly as the Policies APK request classes do
/// (`CreateFamilyGraphQLRequest`, `CreateInsureeGraphQLRequest`, ...).
/// Null optional fields are left out.
abstract final class PolicyMutationInputs {
  /// VIH APK `CreateFamilyGraphQLRequest` (the CSU APK never creates
  /// families).
  static Map<String, dynamic> createFamily(
    PolicyFamilyDraft family, {
    required String clientMutationId,
  }) {
    final head = family.head;
    return _clean({
      'clientMutationId': clientMutationId,
      'clientMutationLabel': 'Create beneficiary',
      'locationId': family.locationId,
      'poverty': family.poverty,
      'familyTypeId': family.familyTypeId,
      'address': family.address,
      'ethnicity': family.ethnicity,
      'confirmationNo': family.confirmationNumber,
      'confirmationTypeId': family.confirmationTypeId,
      'isOffline': family.isOffline,
      'headInsuree': _clean({
        'chfId': head.normalizedChfId,
        'lastName': head.lastName,
        'otherNames': head.otherNames,
        'genderId': head.genderId,
        'dob': _date(head.dateOfBirth),
        'cardIssued': false,
        'email': hivInsureeMarkerEmail,
      }),
    });
  }

  /// VIH APK `CreateInsureeGraphQLRequest`.
  static Map<String, dynamic> createInsuree(
    PolicyInsureeDraft member, {
    required int familyId,
    required String clientMutationId,
  }) => _clean({
    'clientMutationId': clientMutationId,
    'clientMutationLabel': 'Create Insuree',
    'chfId': member.normalizedChfId,
    'familyId': familyId,
    'head': member.isHead,
    'passport': member.identificationNumber,
    'typeOfIdId': member.identificationTypeId,
    'lastName': member.lastName,
    'otherNames': member.otherNames,
    'dob': _date(member.dateOfBirth),
    'genderId': member.genderId,
    'marital': member.maritalStatus,
    'phone': member.phone,
    'email': hivInsureeMarkerEmail,
    'cardIssued': member.cardIssued,
    'relationshipId': member.relationshipId,
    'professionId': member.professionId,
    'healthFacilityId': member.healthFacilityId,
    'currentAddress': member.currentAddress,
    'currentVillageId': member.currentVillageId,
    'geolocation': member.geolocation,
    'photo': _photo(member),
  });

  /// APK `UpdateInsureeGraphQLRequest.update(uuid, member, familyId)`.
  static Map<String, dynamic> updateInsuree(
    PolicyInsureeDraft member, {
    required String uuid,
    required int? familyId,
    required String clientMutationId,
  }) => _clean({
    'clientMutationId': clientMutationId,
    'clientMutationLabel': 'Update Insuree',
    'chfId': member.normalizedChfId,
    'uuid': uuid,
    'familyId': familyId,
    'head': member.isHead,
    'passport': member.identificationNumber,
    'typeOfIdId': member.identificationTypeId,
    'lastName': member.lastName,
    'otherNames': member.otherNames,
    'dob': _date(member.dateOfBirth),
    'genderId': member.genderId,
    'marital': member.maritalStatus,
    'phone': member.phone,
    'email': member.email,
    'cardIssued': member.cardIssued,
    'relationshipId': member.relationshipId,
    'professionId': member.professionId,
    'educationId': member.educationId,
    'healthFacilityId': member.healthFacilityId,
    'currentAddress': member.currentAddress,
    'currentVillageId': member.currentVillageId,
    'geolocation': member.geolocation,
    'photo': _photo(member),
  });

  /// APK `CreatePolicyGraphQLRequest`; `policyNumber` and `pregnancyAge`
  /// only exist in the CSU build.
  static Map<String, dynamic> createPolicy(
    PolicyApplication application,
    PolicyDraft policy, {
    required int familyId,
    required String clientMutationId,
  }) => _clean({
    'clientMutationId': clientMutationId,
    'clientMutationLabel': 'Create Policy',
    'familyId': familyId,
    'enrollDate': _date(policy.enrolmentDate),
    'startDate': _date(policy.startDate),
    'expiryDate': _date(policy.expiryDate),
    'value': policy.value.toDouble(),
    'productId': policy.productId,
    'officerId': policy.officerId,
    if (application == PolicyApplication.csu) ...{
      'policyNumber': _text(policy.policyNumber),
      'pregnancyAge': policy.pregnancyAge,
    },
  });

  /// APK `CreatePremiumGraphQLRequest`; the VIH build also sends the local
  /// premium `id` and `isOffline`.
  static Map<String, dynamic> createPremium(
    PolicyApplication application,
    PolicyPremiumDraft premium, {
    required String policyUuid,
    required String clientMutationId,
  }) => _clean({
    'clientMutationId': clientMutationId,
    'clientMutationLabel': 'Create Premium',
    if (application == PolicyApplication.hiv) 'id': premium.localId,
    'policyUuid': policyUuid,
    'amount': premium.amount.toDouble(),
    'receipt': premium.receipt,
    'payDate': _date(premium.payDate),
    'payType': premium.payType,
    if (application == PolicyApplication.hiv) 'isOffline': true,
    'isPhotoFee': premium.isPhotoFee,
  });

  /// APK `DeletePolicyRenewalGraphQLRequest`: only `uuids`.
  static Map<String, dynamic> deleteRenewal(String uuid) => {
    'uuids': [uuid],
  };

  static Map<String, dynamic>? _photo(PolicyInsureeDraft member) {
    final filename = _text(member.photoFilename);
    final photo = _text(member.photoBase64);
    if (filename == null && photo == null) return null;
    return _clean({'filename': filename, 'photo': photo});
  }

  static String? _date(DateTime? value) =>
      value == null ? null : policyDate(value);

  static String? _text(String? value) {
    final text = value?.trim();
    return text == null || text.isEmpty ? null : text;
  }

  static Map<String, dynamic> _clean(Map<String, dynamic> input) =>
      input..removeWhere((_, value) => value == null);
}
