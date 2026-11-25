import 'package:flutter_test/flutter_test.dart';
import 'package:openimis_claim_policy_app/feature/claims/models/claim_form_rules.dart';
import 'package:openimis_claim_policy_app/feature/claims/models/claim_program.dart';
import 'package:openimis_claim_policy_app/feature/claims/models/claim_submission_model.dart';
import 'package:openimis_claim_policy_app/feature/claims/models/diagnosis_model.dart';

const _csu = ClaimProgram(id: '1', code: 'CSU', name: 'CSU');
const _pal = ClaimProgram(id: '4', code: 'PAL', name: 'Paludisme');
const _diagnosis = Diagnosis(id: '1', code: 'A09', name: 'G');

String? validate({
  String hf = 'HF1',
  String admin = 'CA1',
  String suffix = '0001',
  String chfId = '1',
  DateTime? start,
  DateTime? end,
  Diagnosis? diagnosis = _diagnosis,
  ClaimProgram? program = _csu,
  bool knownProgram = true,
  bool knownDiagnosis = true,
  String prefix = 'HF1.2026.CSU.',
  ClaimVisitType? visit = ClaimVisitType.other,
  int services = 1,
  String testNumber = '',
  bool? tdr,
}) => ClaimFormRules.validate(
  healthFacilityCode: hf,
  claimAdminCode: admin,
  claimAdminMandatory: true,
  claimCodeSuffix: suffix,
  insureeNumber: chfId,
  startDate: start ?? DateTime(2026, 1, 1),
  endDate: end ?? DateTime(2026, 1, 2),
  diagnosis: diagnosis,
  program: program,
  isKnownProgram: (_) => knownProgram,
  isKnownDiagnosis: (_) => knownDiagnosis,
  claimPrefix: prefix,
  visitType: visit,
  serviceCount: services,
  itemCount: 0,
  testNumber: testNumber,
  tdr: tdr,
  now: DateTime(2026, 6, 1, 15),
);

void main() {
  test('valid claim passes; one-character insuree number is accepted', () {
    expect(validate(), isNull);
  });

  test('APK messages in APK order', () {
    expect(validate(hf: '', suffix: ''), 'Please enter Health Facility Code');
    expect(validate(admin: ''), 'Please enter Claim Admin Code');
    expect(validate(suffix: '', chfId: ''), 'Please enter Claim Code');
    expect(validate(chfId: ''), 'Please enter the insuree number');
    expect(
      validate(end: DateTime(2026, 6, 2)),
      'End date cannot be later than the current date.',
    );
    expect(
      validate(end: DateTime(2026, 6, 1)),
      isNull,
      reason: 'today is fine',
    );
    expect(
      validate(start: DateTime(2026, 1, 3)),
      'End date cannot be smaller than the Start date.',
    );
    expect(validate(diagnosis: null), 'Please select diagnoses.');
    expect(validate(program: null), 'Please select program.');
    expect(validate(knownProgram: false), 'Invalid program');
    expect(validate(prefix: ''), 'Please enter the cheque number');
    expect(
      validate(suffix: '12345678'),
      'The claim code must contain maximum 7 characters',
    );
    expect(validate(suffix: '1234567'), isNull);
    expect(validate(visit: null), 'Please select visit type.');
    expect(
      validate(services: 0),
      'Please select at least one item or service to submit the claim.',
    );
    expect(validate(program: _pal), 'Enter the test number');
    expect(validate(program: _pal, testNumber: 'T1'), 'Check the TDR result');
    expect(validate(program: _pal, testNumber: 'T1', tdr: false), isNull);
    expect(validate(knownDiagnosis: false), 'Invalid disease code');
  });

  test('no MPI or cheque length rules (APK 2.4.5)', () {
    expect(validate(chfId: '1' * 25), isNull);
    expect(
      validate(
        program: const ClaimProgram(id: '2', code: 'CCS', name: 'Chèque Santé'),
        prefix: '1',
      ),
      isNull,
    );
  });

  test('locked prefix HF.YEAR.PROG.', () {
    expect(
      ClaimFormRules.claimPrefix(
        healthFacilityCode: 'HF1',
        year: '2026',
        programCode: 'CSU',
      ),
      'HF1.2026.CSU.',
    );
    expect(
      ClaimFormRules.claimPrefix(
        healthFacilityCode: 'HF1',
        year: '',
        programCode: '',
      ),
      'HF1...',
    );
  });

  test('package quantity rules of CustomAdapter', () {
    expect(
      ClaimFormRules.packageQuantity(
        packageType: 'F',
        requested: 5,
        maxQuantity: 3,
      ),
      (quantity: 3, message: 'The maximum quantity for this product is'),
    );
    expect(
      ClaimFormRules.packageQuantity(
        packageType: 'F',
        requested: 2,
        maxQuantity: 3,
      ),
      (quantity: 2, message: null),
    );
    expect(
      ClaimFormRules.packageQuantity(
        packageType: 'P',
        requested: 2,
        maxQuantity: 3,
      ),
      (quantity: 3, message: 'The allowed quantity for this product is'),
    );
    expect(
      ClaimFormRules.packageQuantity(
        packageType: 'P',
        requested: 0,
        maxQuantity: 3,
      ),
      (quantity: 0, message: null),
    );
  });
}
