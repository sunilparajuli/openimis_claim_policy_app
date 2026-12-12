import 'dart:convert';

import 'package:openimis_claim_policy_app/data/remote/json_read.dart';
import 'package:openimis_claim_policy_app/feature/claims/models/claim_master_data.dart';
import 'package:openimis_claim_policy_app/feature/claims/models/claim_program.dart';
import 'package:openimis_claim_policy_app/feature/claims/models/claim_service_item_model.dart';
import 'package:openimis_claim_policy_app/feature/claims/models/diagnosis_model.dart';
import 'package:openimis_claim_policy_app/feature/claims/models/remote_claim.dart';

/// Response mappers for `ClaimQueries`. All server JSON is read through
/// `json_read.dart`.

/// One page of a relay connection paged with `offset`.
typedef ClaimPage<T> = ({List<T> nodes, bool hasNextPage});

/// Decodes a GraphQL relay id the way the APK does
/// (`Base64.decode(id).split(":")[1]`). Plain numeric ids pass through.
String? decodeRelayId(Object? value) {
  final text = jsonString(value)?.trim();
  if (text == null || text.isEmpty) return null;
  if (int.tryParse(text) != null) return text;
  try {
    final decoded = utf8.decode(base64.decode(base64.normalize(text)));
    final separator = decoded.indexOf(':');
    if (separator > 0 && separator < decoded.length - 1) {
      return decoded.substring(separator + 1);
    }
  } on FormatException {
    // Not base64: fall through and keep the raw value.
  }
  return text;
}

ClaimPage<Map<String, dynamic>> _page(Object? connection) => (
  nodes: relayNodes(connection),
  hasNextPage: jsonBool(
    jsonMap(jsonMap(connection)?['pageInfo'])?['hasNextPage'],
  ),
);

/// `GetControls` -> field name -> adjustability.
Map<String, String> controlsFromData(Map<String, dynamic> data) => {
  for (final node in relayNodes(data['control']))
    if (jsonString(node['name']) != null)
      jsonString(node['name'])!: jsonString(node['adjustability']) ?? 'M',
};

/// `GetClaimAdmins` page.
ClaimPage<ClaimAdministratorProfile> claimAdminsFromData(
  Map<String, dynamic> data,
) {
  final page = _page(data['claimAdmins']);
  return (
    nodes: page.nodes.map(_claimAdmin).toList(growable: false),
    hasNextPage: page.hasNextPage,
  );
}

ClaimAdministratorProfile _claimAdmin(Map<String, dynamic> node) {
  final facility = jsonMap(node['healthFacility']);
  final users = relayNodes(jsonMap(node['userSet']));
  final programIds = users.isEmpty
      ? const <String>[]
      : relayNodes(jsonMap(jsonMap(users.first['iUser'])?['programSet']))
            .map((program) => jsonString(program['idProgram']))
            .whereType<String>()
            .toList(growable: false);
  final name = [
    jsonString(node['lastName']),
    jsonString(node['otherNames']),
  ].whereType<String>().join(' ');
  return ClaimAdministratorProfile(
    id: decodeRelayId(node['id']),
    code: jsonString(node['code']) ?? '',
    displayName: name,
    healthFacilityCode: jsonString(facility?['code']) ?? '',
    healthFacilityName: jsonString(facility?['name']) ?? '',
    healthFacilityId: decodeRelayId(facility?['id']),
    programIds: programIds,
  );
}

/// `GetHealthFacility` page: decoded facility id -> programme ids.
ClaimPage<MapEntry<String, List<String>>> healthFacilitiesFromData(
  Map<String, dynamic> data,
) {
  final page = _page(data['healthFacilities']);
  return (
    nodes: [
      for (final node in page.nodes)
        if (decodeRelayId(node['id']) case final id?)
          MapEntry(
            id,
            relayNodes(node['program'])
                .map((program) => jsonString(program['idProgram']))
                .whereType<String>()
                .toList(growable: false),
          ),
    ],
    hasNextPage: page.hasNextPage,
  );
}

/// `ClaimDiagnoses` page.
ClaimPage<Diagnosis> diagnosesFromData(Map<String, dynamic> data) {
  final page = _page(data['diagnoses']);
  return (
    nodes: page.nodes
        .map(
          (node) => Diagnosis(
            id: decodeRelayId(node['id']),
            code: jsonString(node['code']) ?? '',
            name: jsonString(node['name']) ?? '',
          ),
        )
        .where((diagnosis) => diagnosis.code.isNotEmpty)
        .toList(growable: false),
    hasNextPage: page.hasNextPage,
  );
}

/// `ClaimPrograms`.
List<ClaimProgram> programsFromData(Map<String, dynamic> data) =>
    relayNodes(data['program'])
        .map(ClaimProgram.fromJson)
        .where((program) => program.code.isNotEmpty)
        .toList(growable: false);

/// `GetServices` page, with package sub-services / sub-items.
ClaimPage<MedicalService> servicesFromData(Map<String, dynamic> data) {
  final page = _page(data['medicalServices']);
  return (
    nodes: page.nodes.map(_service).toList(growable: false),
    hasNextPage: page.hasNextPage,
  );
}

MedicalService _service(Map<String, dynamic> node) {
  final program = jsonMap(node['program']);
  return MedicalService(
    id: decodeRelayId(node['id']),
    code: jsonString(node['code']) ?? '',
    name: jsonString(node['name']) ?? '',
    price: jsonDouble(node['price']) ?? 0,
    category: jsonString(node['type']),
    programId: jsonString(program?['idProgram']),
    programCode: jsonString(program?['code']),
    packageType: jsonString(node['packagetype']) ?? ServicePackageType.simple,
    subServices: jsonMapList(
      node['serviceserviceSet'],
    ).map((link) => _component(link, 'service')).toList(growable: false),
    subItems: jsonMapList(
      node['servicesLinked'],
    ).map((link) => _component(link, 'item')).toList(growable: false),
  );
}

PackageComponent _component(Map<String, dynamic> link, String key) {
  final target = jsonMap(link[key]);
  return PackageComponent(
    id: decodeRelayId(target?['id']),
    code: jsonString(target?['code']) ?? '',
    name: jsonString(target?['name']) ?? '',
    maxQuantity: jsonInt(link['qtyProvided']) ?? 0,
    price: jsonString(link['priceAsked']) ?? '0',
  );
}

/// `GetMedications` page.
ClaimPage<MedicationItem> medicationsFromData(Map<String, dynamic> data) {
  final page = _page(data['medicalItems']);
  return (
    nodes: page.nodes
        .map(
          (node) => MedicationItem(
            id: decodeRelayId(node['id']),
            code: jsonString(node['code']) ?? '',
            name: jsonString(node['name']) ?? '',
            price: jsonDouble(node['price']) ?? 0,
            unit: jsonString(node['type']),
            programId: jsonString(jsonMap(node['program'])?['idProgram']),
          ),
        )
        .toList(growable: false),
    hasNextPage: page.hasNextPage,
  );
}

/// `ClaimMobileSetup` (APK `GetPaymentList`).
class ClaimPaymentList {
  const ClaimPaymentList({
    required this.administratorId,
    required this.healthFacilityId,
    required this.healthFacilityCode,
    required this.healthFacilityName,
    required this.servicePrices,
    required this.itemPrices,
  });

  final String? administratorId;
  final String? healthFacilityId;
  final String healthFacilityCode;
  final String healthFacilityName;

  /// Service code -> price list price.
  final Map<String, double> servicePrices;

  /// Item code -> price list price.
  final Map<String, double> itemPrices;
}

ClaimPaymentList? paymentListFromData(Map<String, dynamic> data) {
  final admins = relayNodes(data['claimAdmins']);
  if (admins.isEmpty) return null;
  final node = admins.first;
  final facility = jsonMap(node['healthFacility']) ?? const {};
  Map<String, double> prices(Object? priceList, String key) {
    final result = <String, double>{};
    for (final detail in relayNodes(jsonMap(jsonMap(priceList)?['details']))) {
      final entry = jsonMap(detail[key]);
      final code = jsonString(entry?['code']);
      if (code != null) result[code] = jsonDouble(entry?['price']) ?? 0;
    }
    return result;
  }

  return ClaimPaymentList(
    administratorId: decodeRelayId(node['id']),
    healthFacilityId: decodeRelayId(facility['id']),
    healthFacilityCode: jsonString(facility['code']) ?? '',
    healthFacilityName: jsonString(facility['name']) ?? '',
    servicePrices: prices(facility['servicesPricelist'], 'service'),
    itemPrices: prices(facility['itemsPricelist'], 'item'),
  );
}

/// `ClaimInsuree` -> decoded insuree id, or `null` when not found.
String? insureeIdFromData(Map<String, dynamic> data) {
  final nodes = relayNodes(data['insurees']);
  return nodes.isEmpty ? null : decodeRelayId(nodes.first['id']);
}

/// `ValidateClaimCode` -> `true` when the code is available.
bool validateClaimCodeFromData(Map<String, dynamic> data) =>
    jsonBool(data['validateClaimCode']);

/// `ChequeImportLine` -> `(code, status)` lines.
List<({String code, String status})> chequeLinesFromData(
  Map<String, dynamic> data,
) => relayNodes(data['chequeimportline'])
    .map(
      (node) => (
        code: jsonString(node['chequeImportLineCode']) ?? '',
        status: jsonString(node['chequeImportLineStatus']) ?? '',
      ),
    )
    .toList(growable: false);

/// `MobileClaimMutationStatus` -> `(status, error)` of the newest log.
({int? status, String? error})? mutationLogFromData(Map<String, dynamic> data) {
  final nodes = relayNodes(data['mutationLogs']);
  if (nodes.isEmpty) return null;
  return (
    status: jsonInt(nodes.first['status']),
    error: jsonString(nodes.first['error']),
  );
}

/// `GetClaims`.
List<RemoteClaim> remoteClaimsFromData(Map<String, dynamic> data) =>
    relayNodes(data['claims']).map(_remoteClaim).toList(growable: false);

RemoteClaim _remoteClaim(Map<String, dynamic> node) {
  final facility = jsonMap(node['healthFacility']);
  final program = jsonMap(node['program']);
  final insuree = jsonMap(node['insuree']);
  String? icd(String key) => jsonString(jsonMap(node[key])?['name']);
  return RemoteClaim(
    uuid: jsonString(node['uuid']) ?? '',
    code: jsonString(node['code']) ?? '',
    healthFacilityCode: jsonString(facility?['code']) ?? '',
    healthFacilityName: jsonString(facility?['name']) ?? '',
    insureeChfId: jsonString(insuree?['chfId']) ?? '',
    patientName:
        '${jsonString(insuree?['lastName']) ?? ''} '
                '${jsonString(insuree?['otherNames']) ?? ''}'
            .trim(),
    programName: jsonString(program?['nameProgram']) ?? '',
    programCode: jsonString(program?['code']),
    dateClaimed: jsonDate(node['dateClaimed']),
    dateFrom: jsonDate(node['dateFrom']),
    dateTo: jsonDate(node['dateTo']),
    visitType: jsonString(node['visitType']),
    status: RemoteClaimStatus.fromCode(jsonInt(node['status'])),
    mainDiagnosis: icd('icd') ?? '',
    secondaryDiagnoses: [
      for (final key in const ['icd1', 'icd2', 'icd3', 'icd4']) ?icd(key),
    ],
    claimed: jsonDouble(node['claimed']),
    approved: jsonDouble(node['approved']),
    adjustment: jsonString(node['adjustment']),
    explanation: jsonString(node['explanation']),
    guaranteeId: jsonString(node['guaranteeId']),
    services: jsonMapList(
      node['services'],
    ).map((line) => _line(line, 'service')).toList(growable: false),
    items: jsonMapList(
      node['items'],
    ).map((line) => _line(line, 'item')).toList(growable: false),
  );
}

RemoteClaimLine _line(Map<String, dynamic> line, String key) {
  final target = jsonMap(line[key]);
  return RemoteClaimLine(
    code: jsonString(target?['code']) ?? '',
    name: jsonString(target?['name']) ?? '',
    price: jsonDouble(target?['price']) ?? 0,
    quantityProvided: jsonString(line['qtyProvided']) ?? '',
    quantityApproved: jsonString(line['qtyApproved']),
    priceAdjusted: jsonString(line['priceAdjusted']),
    priceValuated: jsonString(line['priceValuated']),
    explanation: jsonString(line['explanation']),
    justification: jsonString(line['justification']),
    packageType: jsonString(target?['packagetype']),
  );
}
