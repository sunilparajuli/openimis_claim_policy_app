import 'package:flutter_test/flutter_test.dart';
import 'package:openimis_claim_policy_app/feature/policies/models/policy_enrollment.dart';
import 'package:openimis_claim_policy_app/feature/policies/models/policy_insuree_rules.dart';

void main() {
  String? check(
    PolicyApplication app,
    String value, [
    List<String> others = const [],
  ]) => PolicyInsureeRules.validateNumber(app, value, otherNumbers: others);

  test('CSU numbers: required, digits only, max 30, unique locally', () {
    expect(check(PolicyApplication.csu, ''), PolicyInsureeRules.fieldRequired);
    expect(
      check(PolicyApplication.csu, '000'),
      PolicyInsureeRules.fieldRequired,
    );
    expect(
      check(PolicyApplication.csu, '1' * 31),
      PolicyInsureeRules.fieldRequired,
    );
    expect(
      check(PolicyApplication.csu, 'AB12'),
      PolicyInsureeRules.invalidCsuNumber,
    );
    expect(
      check(PolicyApplication.csu, '1234', ['1234']),
      PolicyInsureeRules.numberExists,
    );
    expect(check(PolicyApplication.csu, ' 1234 '), isNull);
  });

  test('VIH numbers: all-digit TARV codes are rejected', () {
    expect(
      check(PolicyApplication.hiv, '1234'),
      PolicyInsureeRules.invalidTarvCode,
    );
    expect(check(PolicyApplication.hiv, 'TARV-12'), isNull);
    expect(
      check(PolicyApplication.hiv, 'TARV-12', ['TARV-12']),
      PolicyInsureeRules.numberExists,
    );
  });
}
