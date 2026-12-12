import 'package:openimis_claim_policy_app/data/remote/json_read.dart';

import 'claim_service_item_model.dart';
import 'diagnosis_model.dart';
import 'claim_program.dart';

class ClaimAdministratorProfile {
  const ClaimAdministratorProfile({
    this.id,
    required this.code,
    required this.displayName,
    required this.healthFacilityCode,
    required this.healthFacilityName,
    this.healthFacilityId,
    this.programIds = const [],
  });

  final String? id;
  final String code;
  final String displayName;
  final String healthFacilityCode;
  final String healthFacilityName;
  final String? healthFacilityId;

  /// `userSet…programSet.idProgram` of the administrator's user.
  final List<String> programIds;

  Map<String, dynamic> toJson() => {
    'id': id,
    'code': code,
    'displayName': displayName,
    'healthFacilityCode': healthFacilityCode,
    'healthFacilityName': healthFacilityName,
    'healthFacilityId': healthFacilityId,
    'programIds': programIds,
  };

  factory ClaimAdministratorProfile.fromJson(Map<String, dynamic> json) =>
      ClaimAdministratorProfile(
        id: jsonString(json['id']),
        code: jsonString(json['code']) ?? '',
        displayName: jsonString(json['displayName']) ?? '',
        healthFacilityCode: jsonString(json['healthFacilityCode']) ?? '',
        healthFacilityName: jsonString(json['healthFacilityName']) ?? '',
        healthFacilityId: jsonString(json['healthFacilityId']),
        programIds: _strings(json['programIds']),
      );
}

class ClaimMasterData {
  /// Diagnoses, services and items are all present (a usable catalogue).
  bool get isComplete =>
      diagnoses.isNotEmpty && services.isNotEmpty && items.isNotEmpty;

  const ClaimMasterData({
    required this.administrator,
    required this.diagnoses,
    required this.services,
    required this.items,
    required this.programs,
    this.healthFacilityProgramIds,
    this.controls = const {},
  });

  final ClaimAdministratorProfile administrator;
  final List<Diagnosis> diagnoses;
  final List<MedicalService> services;
  final List<MedicationItem> items;
  final List<ClaimProgram> programs;

  /// Programme ids of the administrator's health facility (`GetHealthFacility`).
  /// `null` when the facility was not returned (APK then offers no programme).
  final List<String>? healthFacilityProgramIds;

  /// `GetControls`: field name -> adjustability (`M`, `O`, `N`).
  final Map<String, String> controls;

  /// APK `getAdjustability`: unknown fields are mandatory.
  String adjustability(String fieldName) => controls[fieldName] ?? 'M';

  /// Programmes common to the facility and the administrator, in the
  /// `GetPrograms` order (APK `ClaimActivity` + `SQLHandler.SearchProgram`).
  List<ClaimProgram> get eligiblePrograms {
    final facility = healthFacilityProgramIds;
    if (facility == null) return const [];
    final allowed = facility.toSet().intersection(
      administrator.programIds.toSet(),
    );
    return programs
        .where((program) => allowed.contains(program.id))
        .toList(growable: false);
  }

  Map<String, dynamic> toJson() => {
    'administrator': administrator.toJson(),
    'diagnoses': diagnoses.map((value) => value.toJson()).toList(),
    'services': services.map((value) => value.toJson()).toList(),
    'items': items.map((value) => value.toJson()).toList(),
    'programs': programs.map((value) => value.toJson()).toList(),
    'healthFacilityProgramIds': healthFacilityProgramIds,
    'controls': controls,
  };

  factory ClaimMasterData.fromJson(
    Map<String, dynamic> json,
  ) => ClaimMasterData(
    administrator: ClaimAdministratorProfile.fromJson(
      jsonMap(json['administrator']) ?? const {},
    ),
    diagnoses: jsonMapList(json['diagnoses']).map(Diagnosis.fromJson).toList(),
    services: jsonMapList(
      json['services'],
    ).map(MedicalService.fromJson).toList(),
    items: jsonMapList(json['items']).map(MedicationItem.fromJson).toList(),
    programs: jsonMapList(json['programs']).map(ClaimProgram.fromJson).toList(),
    healthFacilityProgramIds: json['healthFacilityProgramIds'] is List
        ? _strings(json['healthFacilityProgramIds'])
        : null,
    controls: {
      for (final entry
          in (jsonMap(json['controls']) ?? const <String, dynamic>{}).entries)
        entry.key: jsonString(entry.value) ?? 'M',
    },
  );
}

class ClaimMasterDataStore {
  ClaimMasterData? value;
}

List<String> _strings(Object? value) => value is List
    ? value.map(jsonString).whereType<String>().toList(growable: false)
    : const [];
