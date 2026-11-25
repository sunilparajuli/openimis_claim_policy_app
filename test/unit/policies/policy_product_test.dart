import 'package:flutter_test/flutter_test.dart';
import 'package:openimis_claim_policy_app/feature/policies/models/policy_enrollment.dart';
import 'package:openimis_claim_policy_app/feature/policies/models/policy_product.dart';

import 'policy_test_fakes.dart';

void main() {
  group('getPolicyPeriod', () {
    test('without cycles: start = enrol date, expiry = +period -1 day', () {
      const product = PolicyProduct(
        id: 1,
        code: 'P',
        name: 'P',
        insurancePeriod: 12,
      );
      final period = PolicyMath.period(product, DateTime(2026, 3, 10));
      expect(period.hasCycle, isFalse);
      expect(period.startDate, DateTime(2026, 3, 10));
      expect(period.expiryDate, DateTime(2027, 3, 9));
    });

    test('cycles with grace period pick the first reachable cycle', () {
      const product = PolicyProduct(
        id: 1,
        code: 'P',
        name: 'P',
        insurancePeriod: 12,
        gracePeriod: 1,
        startCycles: ['01-01', '01-07'],
      );
      expect(
        PolicyMath.period(product, DateTime(2026, 2, 1)).startDate,
        DateTime(2026, 1, 1),
      );
      final second = PolicyMath.period(product, DateTime(2026, 2, 2));
      expect(second.hasCycle, isTrue);
      expect(second.startDate, DateTime(2026, 7, 1));
      expect(second.expiryDate, DateTime(2027, 6, 30));
      expect(
        PolicyMath.period(product, DateTime(2026, 8, 2)).startDate,
        DateTime(2027, 1, 1),
      );
    });

    test('months are clamped like Calendar.add', () {
      expect(
        PolicyMath.addMonths(DateTime(2026, 1, 31), 1),
        DateTime(2026, 2, 28),
      );
    });
  });

  group('getPolicyValue', () {
    PolicyInsureeDraft member(int year, {int? relation}) => PolicyInsureeDraft(
      chfId: '$year$relation',
      dateOfBirth: DateTime(year),
      relationshipId: relation,
    );

    test('lump sum wins; members without DOB are not counted', () {
      const product = PolicyProduct(
        id: 1,
        code: 'P',
        name: 'P',
        lumpsum: 10000,
        premiumAdult: 500,
        memberCount: 5,
        registrationFee: 100,
      );
      final value = PolicyMath.newPolicyValue(
        product: product,
        members: const [PolicyInsureeDraft(chfId: '1')],
        enrolDate: DateTime(2026),
        hasCycle: false,
        today: DateTime(2026),
      );
      expect(value, 10000);
    });

    test('adult/child premiums, registration and general assembly fees', () {
      const product = PolicyProduct(
        id: 1,
        code: 'P',
        name: 'P',
        premiumAdult: 1000,
        premiumChild: 400,
        memberCount: 10,
        registrationFee: 100,
        generalAssemblyFee: 50,
      );
      final value = PolicyMath.newPolicyValue(
        product: product,
        members: [member(1980), member(1990), member(2015)],
        enrolDate: DateTime(2026),
        hasCycle: false,
        today: DateTime(2026),
      );
      // 2 adults * 1000 + 1 child * 400 + 3 * 100 + 3 * 50
      expect(value, 2850);
    });

    test('enrolment discount applies only with cycles before the period', () {
      const product = PolicyProduct(
        id: 1,
        code: 'P',
        name: 'P',
        lumpsum: 1000,
        insurancePeriod: 12,
        startCycles: ['01-03'],
        enrolmentDiscountPeriod: 2,
        enrolmentDiscountPerc: 10,
      );
      final value = PolicyMath.newPolicyValue(
        product: product,
        members: const [],
        enrolDate: DateTime(2026, 2, 1),
        hasCycle: true,
      );
      expect(value, 900);
    });
  });

  test('upload age and expiry cap (getNewExpiryDate)', () {
    expect(PolicyMath.age(DateTime(1990, 6, 2), DateTime(2026, 6, 1)), 35);
    expect(
      PolicyMath.newExpiryDate(40, DateTime(2027, 1, 1), DateTime(1986, 7, 1)),
      DateTime(2026, 7, 1),
    );
    expect(
      PolicyMath.newExpiryDate(40, DateTime(2026, 1, 1), DateTime(1986, 7, 1)),
      DateTime(2026, 1, 1),
    );
  });

  group('product lists', () {
    final data = policyMasterData(
      programs: [
        {'idProgram': 1, 'Name': 'CSU'},
        {'idProgram': 2, 'Name': 'VIH'},
        {'idProgram': 3, 'Name': 'Chèque Santé'},
      ],
      locations: [
        {'LocationId': 10, 'LocationName': 'R', 'LocationType': 'R'},
        {
          'LocationId': 20,
          'LocationName': 'D',
          'LocationType': 'D',
          'ParentLocationId': 10,
        },
        {
          'LocationId': 21,
          'LocationName': 'D2',
          'LocationType': 'D',
          'ParentLocationId': 10,
        },
      ],
      products: [
        {
          'ProdId': 1,
          'ProductCode': 'CSU01',
          'Program': '1',
          'DateFrom': '2026-01-01',
          'DateTo': '2026-12-31',
        },
        {
          'ProdId': 2,
          'ProductCode': 'CSU-UF',
          'Program': '2',
          'DateFrom': '2026-01-01',
          'DateTo': '2026-12-31',
        },
        {
          'ProdId': 3,
          'ProductCode': 'VIH01',
          'Program': 2,
          'LocationId': 20,
          'DateFrom': '2026-01-01',
          'DateTo': '2026-12-31',
        },
        {
          'ProdId': 4,
          'ProductCode': 'CS01',
          'Program': '3',
          'LocationId': 21,
          'DateFrom': '2026-01-01',
          'DateTo': '2026-12-31',
        },
        {
          'ProdId': 5,
          'ProductCode': 'OLD',
          'Program': '1',
          'DateFrom': '2020-01-01',
          'DateTo': '2020-12-31',
        },
      ],
    );
    final catalog = data.catalog;
    List<String> codes(PolicyApplication app, {DateTime? date}) => catalog
        .forApplication(app, regionId: 10, districtId: 20, enrolDate: date)
        .map((p) => p.code)
        .toList();

    test('CSU drops VIH products except CSU-UF; other districts excluded', () {
      expect(codes(PolicyApplication.csu), ['CSU01', 'CSU-UF', 'OLD']);
      expect(codes(PolicyApplication.csu, date: DateTime(2026, 5)), [
        'CSU01',
        'CSU-UF',
      ]);
    });

    test('VIH keeps programme "VIH" products except CSU-UF', () {
      expect(codes(PolicyApplication.hiv), ['VIH01']);
    });

    test('no programme named VIH means no products (APK)', () {
      final none = policyMasterData(
        products: [
          {'ProdId': 1, 'ProductCode': 'CSU01', 'Program': '1'},
        ],
        programs: [
          {'idProgram': 1, 'Name': 'CSU'},
        ],
      );
      expect(
        none.catalog.forApplication(
          PolicyApplication.csu,
          regionId: 0,
          districtId: 0,
        ),
        isEmpty,
      );
    });

    test('Chèque Santé products are recognised by programme name', () {
      final cs = data.products.firstWhere((p) => p.code == 'CS01');
      expect(catalog.isChequeSante(cs), isTrue);
      expect(catalog.isChequeSante(data.products.first), isFalse);
    });

    test('reads both APK and legacy master-data spellings', () {
      final legacy = policyMasterData(
        products: [
          {'ProdID': 7, 'code': 'X', 'minAge': 6, 'maxAge': 46},
        ],
      );
      expect(legacy.products.single.id, 7);
      expect(legacy.products.single.minAge, 6);
      expect(legacy.products.single.maxAge, 46);
    });
  });
}
