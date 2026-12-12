import 'package:flutter_test/flutter_test.dart';
import 'package:openimis_claim_policy_app/feature/policies/models/policy_cheque.dart';
import 'package:openimis_claim_policy_app/feature/shared/models/csu_master_data.dart';

void main() {
  const records = [
    CsuMasterDataRecord({
      'chequeImportLineCode': 'N1',
      'chequeImportLineStatus': 'New',
    }),
    CsuMasterDataRecord({
      'chequeImportLineCode': 'U1',
      'chequeImportLineStatus': 'Used',
    }),
    CsuMasterDataRecord({
      'chequeImportLineCode': 'C1',
      'chequeImportLineStatus': 'cancel',
    }),
    CsuMasterDataRecord({
      'chequeImportLineCode': 'O1',
      'chequeImportLineStatus': 'Other',
    }),
  ];

  test('APK isValidPolicyNumber: used, cancel, unknown are rejected', () {
    expect(PolicyCheque.validate('N1', records), isNull);
    expect(PolicyCheque.validate('O1', records), isNull);
    expect(PolicyCheque.validate('U1', records), PolicyCheque.usedMessage);
    expect(PolicyCheque.validate('C1', records), PolicyCheque.cancelledMessage);
    expect(PolicyCheque.validate('X', records), PolicyCheque.unknownMessage);
    expect(PolicyCheque.validate('', records), PolicyCheque.unknownMessage);
  });
}
