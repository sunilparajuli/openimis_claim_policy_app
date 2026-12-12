import 'package:openimis_claim_policy_app/feature/policies/models/policy_product.dart';
import 'package:openimis_claim_policy_app/feature/shared/models/csu_master_data.dart';

/// Case-insensitive reader for master-data records.
///
/// The APK inserts every master-data JSON key as an SQLite column, so the
/// export uses the APK column names (`ProdId`, `MinAge`, `ParentLocationId`).
/// Older Flutter fixtures used other spellings (`ProdID`, `minAge`); reading
/// case-insensitively with aliases accepts both.
class MasterValues {
  MasterValues(Map<String, dynamic> values)
    : _values = {
        for (final entry in values.entries)
          entry.key.toLowerCase(): entry.value,
      };

  final Map<String, Object?> _values;

  Object? raw(List<String> keys) {
    for (final key in keys) {
      final value = _values[key.toLowerCase()];
      if (value != null && value.toString() != 'null' && '$value' != '') {
        return value;
      }
    }
    return null;
  }

  String? string(List<String> keys) => raw(keys)?.toString().trim();

  int? integer(List<String> keys) {
    final value = raw(keys);
    if (value is num) return value.toInt();
    final text = value?.toString().trim();
    if (text == null) return null;
    return int.tryParse(text) ?? double.tryParse(text)?.toInt();
  }

  double number(List<String> keys) {
    final value = raw(keys);
    if (value is num) return value.toDouble();
    return double.tryParse(value?.toString().trim() ?? '') ?? 0;
  }

  DateTime? date(List<String> keys) {
    final text = string(keys);
    if (text == null) return null;
    final parsed = DateTime.tryParse(text);
    return parsed == null
        ? null
        : DateTime(parsed.year, parsed.month, parsed.day);
  }

  bool? boolean(List<String> keys) {
    final value = raw(keys);
    if (value == null) return null;
    if (value is bool) return value;
    final text = value.toString().toLowerCase();
    return text == 'true' || text == '1';
  }
}

class PolicyLocation {
  const PolicyLocation({
    required this.id,
    required this.name,
    required this.type,
    this.code,
    this.parentId,
  });

  factory PolicyLocation.fromRecord(CsuMasterDataRecord record) {
    final v = MasterValues(record.values);
    return PolicyLocation(
      id: v.integer(const ['LocationId', 'id']) ?? 0,
      code: v.string(const ['LocationCode', 'code']),
      name: v.string(const ['LocationName', 'name']) ?? '',
      parentId: v.integer(const ['ParentLocationId', 'parentId', 'parent']),
      type: (v.string(const ['LocationType', 'type']) ?? '').toUpperCase(),
    );
  }

  final int id;
  final String? code;
  final String name;
  final int? parentId;

  /// `R` region, `D` district, `W` ward/municipality, `V` village.
  final String type;
}

class PolicyOfficer {
  const PolicyOfficer({
    required this.id,
    required this.code,
    this.lastName = '',
    this.otherNames = '',
    this.locationId,
    this.worksTo,
  });

  factory PolicyOfficer.fromRecord(CsuMasterDataRecord record) {
    final v = MasterValues(record.values);
    return PolicyOfficer(
      id: v.integer(const ['OfficerId', 'id']) ?? 0,
      code: v.string(const ['Code', 'OfficerCode']) ?? '',
      lastName: v.string(const ['LastName']) ?? '',
      otherNames: v.string(const ['OtherNames']) ?? '',
      locationId: v.integer(const ['LocationId']),
      worksTo: v.date(const ['WorksTo']),
    );
  }

  final int id;
  final String code;
  final String lastName;
  final String otherNames;

  /// District the officer works in.
  final int? locationId;
  final DateTime? worksTo;

  /// APK `OtherNames || ' ' || LastName`.
  String get name => '$otherNames $lastName';
}

class PolicyPayer {
  const PolicyPayer({required this.id, required this.name, this.locationId});

  factory PolicyPayer.fromRecord(CsuMasterDataRecord record) {
    final v = MasterValues(record.values);
    return PolicyPayer(
      id: v.integer(const ['PayerId', 'id']) ?? 0,
      name: v.string(const ['PayerName', 'name']) ?? '',
      locationId: v.integer(const ['LocationId']),
    );
  }

  final int id;
  final String name;
  final int? locationId;
}

class PolicyProgram {
  const PolicyProgram({required this.id, required this.name, this.code});

  factory PolicyProgram.fromRecord(CsuMasterDataRecord record) {
    final v = MasterValues(record.values);
    return PolicyProgram(
      id: v.string(const ['idProgram', 'id']) ?? '',
      name: v.string(const ['Name', 'name']) ?? '',
      code: v.string(const ['programCode', 'code']),
    );
  }

  /// `idProgram`, compared as text with the product `Program` column.
  final String id;
  final String name;
  final String? code;
}

/// Labelled option (`Code`/`AltLanguage` style dropdowns).
class PolicyOption<T> {
  const PolicyOption(this.value, this.label);
  final T value;
  final String label;
}

/// Policy-feature view of the downloaded master data.
class PolicyMasterData {
  PolicyMasterData(this.data)
    : locations = data
          .records('locations')
          .map(PolicyLocation.fromRecord)
          .where((location) => location.id != 0)
          .toList(growable: false),
      officers = data
          .records('officers')
          .map(PolicyOfficer.fromRecord)
          .where((officer) => officer.code.isNotEmpty)
          .toList(growable: false),
      programs = data
          .records('programs')
          .map(PolicyProgram.fromRecord)
          .toList(growable: false),
      products = data
          .records('products')
          .map(PolicyProduct.tryFromRecord)
          .whereType<PolicyProduct>()
          .toList(growable: false);

  final CsuMasterData data;
  final List<PolicyLocation> locations;
  final List<PolicyOfficer> officers;
  final List<PolicyProgram> programs;
  final List<PolicyProduct> products;

  PolicyLocation? location(int? id) =>
      id == null ? null : locations.where((item) => item.id == id).firstOrNull;

  List<PolicyLocation> _children(String type, int? parentId) => locations
      .where((item) => item.type == type && item.parentId == parentId)
      .toList(growable: false);

  /// APK `getRegionsWO`.
  List<PolicyLocation> get allRegions =>
      locations.where((item) => item.type == 'R').toList(growable: false);

  /// APK `getRegions`: the officer's region when the officer has a location.
  List<PolicyLocation> regions(PolicyOfficer? officer) {
    final officerLocation = officer?.locationId;
    if (officerLocation == null) return allRegions;
    final parent = location(officerLocation)?.parentId;
    return locations.where((item) => item.id == parent).toList(growable: false);
  }

  /// APK `getDistricts(RegionId)`: restricted to the officer's district.
  List<PolicyLocation> districts(int? regionId, PolicyOfficer? officer) =>
      _children('D', regionId)
          .where(
            (item) =>
                officer?.locationId == null || item.id == officer!.locationId,
          )
          .toList(growable: false);

  List<PolicyLocation> wards(int? districtId) => _children('W', districtId);

  List<PolicyLocation> villages(int? wardId) => _children('V', wardId);

  /// APK `getOfficerLocation`: region and district of the officer's district.
  ({int regionId, int districtId})? officerRegionDistrict(
    PolicyOfficer? officer,
  ) {
    final district = location(officer?.locationId);
    if (district == null || district.type != 'D') return null;
    return (regionId: district.parentId ?? 0, districtId: district.id);
  }

  /// APK `isOfficerCodeValid`: case-insensitive code lookup.
  PolicyOfficer? officerByCode(String code) {
    final wanted = code.trim().toLowerCase();
    if (wanted.isEmpty) return null;
    return officers
        .where((officer) => officer.code.toLowerCase() == wanted)
        .firstOrNull;
  }

  /// APK `getPayers(RegionId, DistrictId)`.
  List<PolicyPayer> payers(int? regionId, int? districtId) => data
      .records('payers')
      .map(PolicyPayer.fromRecord)
      .where(
        (payer) =>
            payer.locationId == null ||
            payer.locationId == 0 ||
            payer.locationId == regionId ||
            payer.locationId == districtId,
      )
      .toList(growable: false);

  List<PolicyOption<int>> get relations => data
      .records('relations')
      .map((record) {
        final v = MasterValues(record.values);
        final id = v.integer(const ['RelationId', 'id']);
        if (id == null) return null;
        return PolicyOption(
          id,
          v.string(const ['AltLanguage', 'Relation', 'name']) ?? '$id',
        );
      })
      .whereType<PolicyOption<int>>()
      .toList(growable: false);

  List<PolicyOption<String>> get genders => data
      .records('genders')
      .map((record) {
        final v = MasterValues(record.values);
        final code = v.string(const ['Code', 'code']);
        if (code == null) return null;
        return PolicyOption(
          code,
          v.string(const ['AltLanguage', 'Gender', 'name']) ?? code,
        );
      })
      .whereType<PolicyOption<String>>()
      .toList(growable: false);

  PolicyRules get rules => PolicyRules(data.records('phoneDefaults'));

  PolicyProductCatalog get catalog => PolicyProductCatalog(
    products: products,
    programs: programs,
    locations: locations,
  );
}

/// `tblIMISDefaultsPhone` rules (APK `getRule`).
class PolicyRules {
  PolicyRules(Iterable<CsuMasterDataRecord> records) : _rules = {} {
    for (final record in records) {
      final values = MasterValues(record.values);
      final name = values.string(const ['RuleName']);
      if (name != null) {
        _rules[name] = values.boolean(const ['RuleValue']) ?? false;
      }
    }
  }

  final Map<String, bool> _rules;

  bool rule(String name, {bool defaultValue = false}) =>
      _rules[name] ?? defaultValue;

  /// APK `isPolicyRequired`.
  bool get policyRequired => !rule('AllowFamilyWithoutPolicy');

  /// APK `getRule("ShowPaymentOption", true)`.
  bool get showPaymentOption => rule('ShowPaymentOption', defaultValue: true);

  /// APK `isContributionRequired`.
  bool get contributionRequired =>
      !rule('AllowPolicyWithoutPremium') && showPaymentOption;
}
