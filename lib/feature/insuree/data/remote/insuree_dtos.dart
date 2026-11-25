import 'dart:convert';
import 'dart:typed_data';

import 'package:openimis_claim_policy_app/data/remote/json_read.dart';
import 'package:openimis_claim_policy_app/feature/insuree/models/insuree_model.dart';

/// Wire format of one `insurees.edges.node` returned by `GetInsureeInquire`,
/// mapped like the APK `FetchInsureeInquire` use case.
class InsureeInquireDto {
  const InsureeInquireDto(this.node);

  final Map<String, dynamic> node;

  /// First node of the `insurees` connection, or null when the server
  /// returned no edge (the APKs raise HTTP 404 "RecordNotFound").
  static InsureeInquireDto? fromResponse(Map<String, dynamic> data) {
    final nodes = relayNodes(data['insurees']);
    return nodes.isEmpty ? null : InsureeInquireDto(nodes.first);
  }

  Insuree toModel() {
    final photos = _photos(node['photos']);
    return Insuree(
      id: decodeRelayId(jsonString(node['id'])),
      uuid: jsonString(node['uuid']),
      familyUuid: jsonString(jsonMap(node['family'])?['uuid']),
      chfId: jsonString(node['chfId'])?.trim() ?? '',
      // Java concatenation `lastName + " " + otherNames`.
      fullName:
          '${jsonString(node['lastName']) ?? ''} '
          '${jsonString(node['otherNames']) ?? ''}',
      dob: _date(node['dob']),
      gender: jsonString(jsonMap(node['gender'])?['gender']),
      photoPath: _photoPath(photos),
      photoBytes: _photoBytes(photos),
      policies: relayNodes(
        node['insureePolicies'],
      ).map(_policy).toList(growable: false),
    );
  }

  static InsureePolicy _policy(Map<String, dynamic> edgeNode) {
    final policy = jsonMap(edgeNode['policy']) ?? const <String, dynamic>{};
    final product = jsonMap(policy['product']) ?? const <String, dynamic>{};
    return InsureePolicy(
      code: jsonString(product['code']) ?? '',
      name: jsonString(product['name']) ?? '',
      value: jsonDouble(policy['value']),
      enrollDate: _date(policy['enrollDate']),
      expiryDate: _date(policy['expiryDate']),
      status: InsureePolicyStatus.fromServer(jsonInt(policy['status'])),
      deductibleType: jsonDouble(product['deductible']),
      deductibleIp: jsonDouble(product['deductibleIp']),
      deductibleOp: jsonDouble(product['deductibleOp']),
      ceilingIp: jsonDouble(product['ceilingIp']),
      ceilingOp: jsonDouble(product['ceilingOp']),
      antenatalAmountLeft: jsonDouble(product['maxAmountAntenatal']),
      consultationAmountLeft: jsonDouble(product['maxAmountConsultation']),
      deliveryAmountLeft: jsonDouble(product['maxAmountDelivery']),
      hospitalizationAmountLeft: jsonDouble(
        product['maxAmountHospitalization'],
      ),
      surgeryAmountLeft: jsonDouble(product['maxAmountSurgery']),
      totalAdmissionsLeft: jsonInt(product['maxNoHospitalization']),
      totalAntenatalLeft: jsonInt(product['maxNoAntenatal']),
      totalConsultationsLeft: jsonInt(product['maxNoConsultation']),
      totalDeliveriesLeft: jsonInt(product['maxNoDelivery']),
      totalSurgeriesLeft: jsonInt(product['maxNoSurgery']),
      totalVisitsLeft: jsonInt(product['maxNoVisits']),
    );
  }

  /// `photos` is a list in the APK schema; a single object is tolerated.
  static List<Map<String, dynamic>> _photos(Object? value) {
    final single = jsonMap(value);
    return single != null ? [single] : jsonMapList(value);
  }

  /// `PhotoUtils.getPhotoPath`: `folder` with `\` turned into `/` and a
  /// trailing `/`, followed by `filename`.
  static String? _photoPath(List<Map<String, dynamic>> photos) {
    for (final photo in photos) {
      final fileName = jsonString(photo['filename']);
      if (fileName == null) continue;
      var folder = jsonString(photo['folder']);
      if (folder == null) return fileName;
      folder = folder.replaceAll(r'\', '/');
      return folder.endsWith('/') ? '$folder$fileName' : '$folder/$fileName';
    }
    return null;
  }

  static Uint8List? _photoBytes(List<Map<String, dynamic>> photos) {
    for (final photo in photos) {
      final encoded = jsonString(photo['photo']);
      if (encoded == null) continue;
      try {
        return base64.decode(
          base64.normalize(encoded.replaceAll(RegExp(r'\s'), '')),
        );
      } on FormatException {
        continue;
      }
    }
    return null;
  }

  /// Date part of an ISO date or date-time string.
  static String? _date(Object? value) {
    final date = jsonDate(value);
    if (date == null) return null;
    return '${date.year.toString().padLeft(4, '0')}-'
        '${date.month.toString().padLeft(2, '0')}-'
        '${date.day.toString().padLeft(2, '0')}';
  }
}

/// Relay global ID `base64("InsureeGQLType:123")` -> `123`. Returns the
/// original value when it is not a relay ID.
String? decodeRelayId(String? value) {
  if (value == null) return null;
  try {
    final decoded = utf8.decode(base64.decode(base64.normalize(value)));
    final separator = decoded.indexOf(':');
    if (separator > 0 && separator < decoded.length - 1) {
      return decoded.substring(separator + 1);
    }
  } on FormatException {
    // Already a plain ID.
  }
  return value;
}
