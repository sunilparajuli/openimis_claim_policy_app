import 'package:openimis_claim_policy_app/feature/policies/models/policy_enrollment.dart';
import 'package:openimis_claim_policy_app/feature/policies/models/policy_master_data.dart';
import 'package:openimis_claim_policy_app/feature/shared/models/csu_master_data.dart';

/// A `tblProduct` row with the fields the APK policy maths read.
class PolicyProduct {
  const PolicyProduct({
    required this.id,
    required this.code,
    required this.name,
    this.programId,
    this.locationId,
    this.dateFrom,
    this.dateTo,
    this.insurancePeriod = 0,
    this.startCycles = const [],
    this.gracePeriod = 0,
    this.lumpsum = 0,
    this.premiumAdult = 0,
    this.premiumChild = 0,
    this.registrationLumpsum = 0,
    this.registrationFee = 0,
    this.generalAssemblyLumpsum = 0,
    this.generalAssemblyFee = 0,
    this.threshold = 0,
    this.memberCount = 0,
    this.enrolmentDiscountPeriod = 0,
    this.enrolmentDiscountPerc = 0,
    this.renewalDiscountPeriod = 0,
    this.renewalDiscountPerc = 0,
    this.maxInstallments = 0,
    this.minAge = 0,
    this.maxAge = 0,
  });

  /// Null when the record has no server ID (it cannot be enrolled).
  static PolicyProduct? tryFromRecord(CsuMasterDataRecord record) {
    final v = MasterValues(record.values);
    final id = v.integer(const ['ProdId', 'ProductId', 'id']);
    if (id == null) return null;
    return PolicyProduct(
      id: id,
      code: v.string(const ['ProductCode', 'code']) ?? '',
      name: v.string(const ['ProductName', 'name']) ?? '',
      programId: _program(record),
      locationId: v.integer(const ['LocationId']),
      dateFrom: v.date(const ['DateFrom']),
      dateTo: v.date(const ['DateTo']),
      insurancePeriod: v.integer(const ['InsurancePeriod']) ?? 0,
      startCycles: [
        for (final key in const [
          'StartCycle1',
          'StartCycle2',
          'StartCycle3',
          'StartCycle4',
        ])
          v.string([key]),
      ],
      gracePeriod: v.integer(const ['GracePeriod']) ?? 0,
      lumpsum: v.number(const ['Lumpsum', 'LumpSum']),
      premiumAdult: v.number(const ['PremiumAdult']),
      premiumChild: v.number(const ['PremiumChild']),
      registrationLumpsum: v.number(const ['RegistrationLumpsum']),
      registrationFee: v.number(const ['RegistrationFee']),
      generalAssemblyLumpsum: v.number(const ['GeneralAssemblyLumpsum']),
      generalAssemblyFee: v.number(const ['GeneralAssemblyFee']),
      threshold: v.number(const ['Threshold']),
      memberCount: v.integer(const ['MemberCount']) ?? 0,
      enrolmentDiscountPeriod:
          v.integer(const ['EnrolmentDiscountPeriod']) ?? 0,
      enrolmentDiscountPerc: v.number(const ['EnrolmentDiscountPerc']),
      renewalDiscountPeriod: v.integer(const ['RenewalDiscountPeriod']) ?? 0,
      renewalDiscountPerc: v.number(const ['RenewalDiscountPerc']),
      maxInstallments: v.integer(const ['MaxInstallments']) ?? 0,
      minAge: v.integer(const ['MinAge']) ?? 0,
      maxAge: v.integer(const ['MaxAge']) ?? 0,
    );
  }

  static String? _program(CsuMasterDataRecord record) {
    final value = MasterValues(record.values).raw(const ['Program']);
    if (value is Map) return (value['id'] ?? value['code'])?.toString();
    return value?.toString().trim();
  }

  final int id;
  final String code;
  final String name;

  /// `Program` column: the `idProgram` of the product's programme.
  final String? programId;

  /// Null for national products, otherwise a region or district.
  final int? locationId;
  final DateTime? dateFrom;
  final DateTime? dateTo;

  /// Months.
  final int insurancePeriod;

  /// `StartCycle1..4` as `dd-MM`.
  final List<String?> startCycles;

  /// Months.
  final int gracePeriod;
  final double lumpsum;
  final double premiumAdult;
  final double premiumChild;
  final double registrationLumpsum;
  final double registrationFee;
  final double generalAssemblyLumpsum;
  final double generalAssemblyFee;
  final double threshold;
  final int memberCount;
  final int enrolmentDiscountPeriod;
  final double enrolmentDiscountPerc;
  final int renewalDiscountPeriod;
  final double renewalDiscountPerc;
  final int maxInstallments;

  /// Zero means no limit.
  final int minAge;
  final int maxAge;

  /// APK `ProductNameCombined`.
  String get displayName => '$code - $name';
}

class PolicyPeriod {
  const PolicyPeriod({
    required this.startDate,
    required this.expiryDate,
    required this.hasCycle,
  });

  final DateTime startDate;
  final DateTime expiryDate;
  final bool hasCycle;
}

/// Ports of the APK policy maths (`ClientAndroidInterface`).
abstract final class PolicyMath {
  /// APK `getPolicyPeriod(ProdId, EnrollDate)`.
  static PolicyPeriod period(PolicyProduct product, DateTime enrolDate) {
    final enrol = _day(enrolDate);
    final cycles = [
      for (final cycle in product.startCycles) _cycle(cycle, enrol.year),
    ];
    while (cycles.length < 4) {
      cycles.add(null);
    }
    final DateTime start;
    final bool hasCycle;
    final first = cycles[0];
    if (first != null) {
      hasCycle = true;
      bool within(DateTime? cycle) =>
          cycle != null &&
          !enrol.isAfter(addMonths(cycle, product.gracePeriod));
      if (within(first)) {
        start = first;
      } else if (within(cycles[1])) {
        start = cycles[1]!;
      } else if (within(cycles[2])) {
        start = cycles[2]!;
      } else if (within(cycles[3])) {
        start = cycles[3]!;
      } else {
        start = addYears(first, 1);
      }
    } else {
      hasCycle = false;
      start = enrol;
    }
    final end = addMonths(start, product.insurancePeriod);
    return PolicyPeriod(
      startDate: start,
      expiryDate: DateTime(end.year, end.month, end.day - 1),
      hasCycle: hasCycle,
    );
  }

  /// APK `getPolicyValue(enrollDate, ProductId, FamilyId, startDate,
  /// HasCycle, 0, "N", isOffline)` for a new local policy.
  ///
  /// Members are the family's local insurees; ages are the APK's
  /// `strftime('%Y','now') - strftime('%Y', DOB)`, and members without a date
  /// of birth (CSU hides it) are not counted, as in SQLite.
  static double newPolicyValue({
    required PolicyProduct product,
    required List<PolicyInsureeDraft> members,
    required DateTime enrolDate,
    required bool hasCycle,
    DateTime? today,
  }) {
    final year = (today ?? DateTime.now()).year;
    bool adult(PolicyInsureeDraft m) => year - m.dateOfBirth!.year >= 18;
    bool other(PolicyInsureeDraft m) => (m.relationshipId ?? 0) == 7;
    final dated = members.where((m) => m.dateOfBirth != null).toList();
    final memberCount = product.memberCount;

    var adults = dated.where((m) => adult(m) && !other(m)).length;
    if (adults > memberCount) adults = memberCount;
    var children = dated.where((m) => !adult(m) && !other(m)).length;
    if (adults + children >= memberCount) children = memberCount - adults;
    var otherAdults = dated.where((m) => adult(m) && other(m)).length;
    if (adults + children + otherAdults >= memberCount) {
      otherAdults = memberCount - (adults + children);
    }
    final otherChildren = dated.where((m) => !adult(m) && other(m)).length;
    if (adults + children + otherAdults + otherChildren >= memberCount) {
      // Sic: the APK assigns OAdultMembers here, not OChildMembers.
      otherAdults = memberCount - (adults + children + otherAdults);
    }

    final threshold = product.threshold;
    var extraAdult = 0;
    var extraChild = 0;
    if (threshold > 0 && adults > threshold) {
      extraAdult = (adults - threshold).toInt();
    }
    if (threshold > 0 && children > threshold - adults + extraAdult) {
      extraChild = (children - (threshold - adults + extraAdult)).toInt();
    }

    var contribution = product.lumpsum > 0
        ? product.lumpsum
        : adults * product.premiumAdult + children * product.premiumChild;
    final everyone = adults + children + otherAdults + otherChildren;
    final generalAssembly = product.generalAssemblyLumpsum > 0
        ? product.generalAssemblyLumpsum
        : everyone * product.generalAssemblyFee;
    final registration = product.registrationLumpsum > 0
        ? product.registrationLumpsum
        : everyone * product.registrationFee;
    contribution +=
        (extraAdult + otherAdults) * product.premiumAdult +
        (extraChild + otherChildren) * product.premiumChild;
    var value = contribution + generalAssembly + registration;

    final start = period(product, enrolDate).startDate;
    final minDiscountDate = addMonths(start, product.enrolmentDiscountPeriod);
    if (_day(enrolDate).isBefore(minDiscountDate) && hasCycle) {
      value -= value * 0.01 * product.enrolmentDiscountPerc;
    }
    return value;
  }

  /// APK upload: `Period.between(dob, today).getYears()`.
  static int age(DateTime dateOfBirth, DateTime onDate) {
    var age = onDate.year - dateOfBirth.year;
    if (onDate.month < dateOfBirth.month ||
        (onDate.month == dateOfBirth.month && onDate.day < dateOfBirth.day)) {
      age--;
    }
    return age;
  }

  /// APK `getNewExpiryDate(maxAge, expiryDate, dob)`.
  static DateTime newExpiryDate(int maxAge, DateTime expiry, DateTime dob) {
    if (age(dob, expiry) < maxAge) return expiry;
    return addYears(dob, maxAge);
  }

  /// `Calendar.add(MONTH, n)`: the day is clamped to the target month.
  static DateTime addMonths(DateTime date, int months) {
    final total = date.year * 12 + date.month - 1 + months;
    final year = total ~/ 12;
    final month = total % 12 + 1;
    final lastDay = DateTime(year, month + 1, 0).day;
    return DateTime(year, month, date.day > lastDay ? lastDay : date.day);
  }

  static DateTime addYears(DateTime date, int years) =>
      addMonths(date, years * 12);

  static DateTime? _cycle(String? value, int year) {
    if (value == null || value.isEmpty || value == 'null') return null;
    final parts = value.split(RegExp(r'[-/]'));
    if (parts.length < 2) return null;
    final day = int.tryParse(parts[0]);
    final month = int.tryParse(parts[1]);
    if (day == null || month == null) return null;
    // SimpleDateFormat is lenient: overflow rolls into the next month.
    return DateTime(year, month, day);
  }

  static DateTime _day(DateTime value) =>
      DateTime(value.year, value.month, value.day);
}

/// Product lists of the Policy form (`getProducts`, `getCSUProducts`,
/// `getVIHProducts`, `checkCsProduct`).
class PolicyProductCatalog {
  const PolicyProductCatalog({
    required this.products,
    required this.programs,
    required this.locations,
  });

  final List<PolicyProduct> products;
  final List<PolicyProgram> programs;
  final List<PolicyLocation> locations;

  /// APK `getProducts(RegionId, DistrictId, EnrolmentDate)`.
  List<PolicyProduct> available({
    required int regionId,
    required int districtId,
    DateTime? enrolDate,
  }) => products
      .where((product) {
        final locationId = product.locationId;
        if (locationId != null && locationId != 0) {
          final location = locations
              .where((item) => item.id == locationId)
              .firstOrNull;
          if (location == null) return false;
          final matches = switch (location.type) {
            'R' => location.id == regionId,
            'D' => location.parentId == regionId && location.id == districtId,
            _ => false,
          };
          if (!matches) return false;
        }
        if (enrolDate == null) return true;
        final from = product.dateFrom;
        final to = product.dateTo;
        if (from == null || to == null) return false;
        final day = DateTime(enrolDate.year, enrolDate.month, enrolDate.day);
        return !day.isBefore(from) && !day.isAfter(to);
      })
      .toList(growable: false);

  String? get _vihProgramId =>
      programs.where((program) => program.name == 'VIH').firstOrNull?.id;

  /// APK `getCSUProducts` / `getVIHProducts`.
  List<PolicyProduct> forApplication(
    PolicyApplication application, {
    required int regionId,
    required int districtId,
    DateTime? enrolDate,
  }) {
    final vih = _vihProgramId;
    if (vih == null || vih.isEmpty) return const [];
    final candidates = available(
      regionId: regionId,
      districtId: districtId,
      enrolDate: enrolDate,
    );
    return switch (application) {
      PolicyApplication.csu =>
        candidates
            .where((p) => !_sameId(p.programId, vih) || p.code == 'CSU-UF')
            .toList(growable: false),
      PolicyApplication.hiv =>
        candidates
            .where((p) => _sameId(p.programId, vih) && p.code != 'CSU-UF')
            .toList(growable: false),
    };
  }

  /// APK `getIdCsProgram`.
  String? get chequeSanteProgramId => programs
      .where((program) {
        final name = program.name.toUpperCase();
        return name == 'CHEQUE SANTE' ||
            name == 'CHEQUE SANTÉ' ||
            name == 'CHÈQUE SANTÉ';
      })
      .lastOrNull
      ?.id;

  /// APK `checkCsProduct`.
  bool isChequeSante(PolicyProduct product) {
    final id = chequeSanteProgramId ?? '0';
    return _sameId(product.programId, id);
  }

  static bool _sameId(String? a, String? b) {
    if (a == null || b == null) return false;
    final left = a.trim();
    final right = b.trim();
    if (left == right) return true;
    final l = num.tryParse(left);
    final r = num.tryParse(right);
    return l != null && r != null && l == r;
  }
}
