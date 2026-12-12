/// The CSU server's downloaded master-data document.
///
/// Values are retained in their source JSON shape because the backend owns
/// these schemas. The app exposes record helpers for the sections used by
/// claims and policy workflows without discarding other documented sections.
class CsuMasterData {
  CsuMasterData._(this._values, this._chequeStatuses);

  static const requiredSections = <String>[
    'confirmationTypes',
    'controls',
    'education',
    'familyTypes',
    'hf',
    'identificationTypes',
    'languages',
    'locations',
    'officers',
    'payers',
    'products',
    'professions',
    'relations',
    'phoneDefaults',
    'genders',
    'programs',
    'cheques',
    'ModuleConfiguration',
  ];

  final Map<String, dynamic> _values;

  /// Cheque code -> status (`chequeImportLineStatus`).
  final Map<String, String> _chequeStatuses;

  factory CsuMasterData.fromJson(Map<String, dynamic> json) {
    final missing = requiredSections.where((key) => !json.containsKey(key));
    if (missing.isNotEmpty) {
      throw FormatException(
        'Master data is missing required sections: ${missing.join(', ')}',
      );
    }
    final values = Map<String, dynamic>.from(json);
    values['ModuleConfiguration'] = _onlyExposedFrontendConfiguration(
      values['ModuleConfiguration'],
    );
    // Large downloads arrive as a prebuilt table (see the repository's
    // decoder); small documents (demo, tests) keep the `cheques` rows.
    final compact = values.remove('_chequeStatuses');
    final chequeStatuses = compact is Map
        ? Map<String, String>.from(compact)
        : <String, String>{
            for (final record in _recordsOf(values['cheques']))
              ?_chequeCode(record): _chequeStatus(record),
          };
    return CsuMasterData._(
      Map<String, dynamic>.unmodifiable(values),
      Map<String, String>.unmodifiable(chequeStatuses),
    );
  }

  Map<String, dynamic> toJson() => Map<String, dynamic>.from(_values);

  Object? section(String key) => _values[key];

  /// Read list or object-map sections without assuming one backend encoding.
  List<CsuMasterDataRecord> records(String key) => _recordsOf(_values[key]);

  static List<CsuMasterDataRecord> _recordsOf(Object? section) {
    if (section is List) {
      return section
          .whereType<Map>()
          .map((entry) => CsuMasterDataRecord(_stringMap(entry)))
          .toList(growable: false);
    }
    if (section is Map) {
      return section.entries
          .where((entry) => entry.value is Map)
          .map((entry) {
            final value = _stringMap(entry.value as Map);
            value.putIfAbsent('code', () => entry.key.toString());
            return CsuMasterDataRecord(Map.unmodifiable(value));
          })
          .toList(growable: false);
    }
    return const [];
  }

  List<CsuMasterDataRecord> get products => records('products');
  List<CsuMasterDataRecord> get programs => records('programs');

  /// Number of Chèque Santé lines known offline.
  int get chequeCount => _chequeStatuses.length;

  /// Status of a Chèque Santé line (APK `getChequeStatut`), '' when unknown.
  String chequeStatus(String code) => _chequeStatuses[code] ?? '';

  static String? _chequeCode(CsuMasterDataRecord record) =>
      (record['chequeImportLineCode'] ?? record['code'])?.toString();

  static String _chequeStatus(CsuMasterDataRecord record) =>
      (record['chequeImportLineStatus'] ?? record['status'])?.toString() ?? '';

  /// Only exposed frontend settings are available to app workflows.
  List<CsuMasterDataRecord> get exposedFrontendConfiguration =>
      records('ModuleConfiguration').toList(growable: false);

  static bool _isTrue(Object? value) =>
      value == true || value?.toString().toLowerCase() == 'true';

  static Object? _onlyExposedFrontendConfiguration(Object? value) {
    bool isExposedFrontend(Object? candidate) =>
        candidate is Map &&
        candidate['layer']?.toString().toLowerCase() == 'fe' &&
        _isTrue(candidate['is_exposed']);

    if (value is List) {
      return value.where(isExposedFrontend).toList(growable: false);
    }
    if (value is Map) {
      return Map<String, dynamic>.fromEntries(
        value.entries
            .where((entry) => isExposedFrontend(entry.value))
            .map((entry) => MapEntry(entry.key.toString(), entry.value)),
      );
    }
    return const [];
  }

  static Map<String, dynamic> _stringMap(Map value) => {
    for (final entry in value.entries) entry.key.toString(): entry.value,
  };
}

/// A backend record whose unrecognized fields remain available in [values].
class CsuMasterDataRecord {
  const CsuMasterDataRecord(this.values);

  final Map<String, dynamic> values;

  Object? operator [](String key) => values[key];

  int? get id => _nullableInt(
    _first(const [
      'id',
      'ProdID',
      'ProductID',
      'LocationId',
      'OfficerID',
      'HfID',
      'EducationId',
      'ProfessionId',
      'RelationId',
      'idProgram',
    ]),
  );

  String? get code => _first(const [
    'code',
    'Code',
    'ProductCode',
    'LocationCode',
    'HFCode',
    'FamilyTypeCode',
    'IdentificationCode',
    'programCode',
    'chequeImportLineCode',
  ])?.toString();

  String? get name => _first(const [
    'name',
    'ProductName',
    'LocationName',
    'HFName',
    'FamilyType',
    'IdentificationTypes',
    'Education',
    'Profession',
    'Relation',
    'Gender',
    'Name',
  ])?.toString();

  String? get program {
    final value = values['program'];
    if (value is Map) {
      return value['code']?.toString() ?? value['id']?.toString();
    }
    return value?.toString();
  }

  /// In CSU product rules, zero means there is no age limit.
  int get minAge => _asInt(values['minAge']);
  int get maxAge => _asInt(values['maxAge']);

  static int _asInt(Object? value) {
    if (value is num) return value.toInt();
    return int.tryParse(value?.toString() ?? '') ?? 0;
  }

  Object? _first(List<String> keys) {
    for (final key in keys) {
      final value = values[key];
      if (value != null && value.toString().isNotEmpty) return value;
    }
    return null;
  }

  static int? _nullableInt(Object? value) {
    if (value is num) return value.toInt();
    return int.tryParse(value?.toString() ?? '');
  }
}
