import 'package:openimis_claim_policy_app/feature/policies/models/policy_master_data.dart';
import 'package:openimis_claim_policy_app/feature/shared/models/csu_master_data.dart';

/// Chèque Santé policy-number check (APK `isValidPolicyNumber`).
abstract final class PolicyCheque {
  static const usedMessage = 'This cheque number already used';
  static const cancelledMessage = 'This cheque number was aborted';
  static const unknownMessage = 'This cheque number not exist';

  /// APK `getChequeStatut`: status of the `tblCheque` row, '' when unknown.
  static String status(String code, Iterable<CsuMasterDataRecord> records) {
    for (final record in records) {
      final values = MasterValues(record.values);
      if (values.string(const ['chequeImportLineCode', 'code']) == code) {
        return values.string(const ['chequeImportLineStatus', 'status']) ?? '';
      }
    }
    return '';
  }

  /// Null when the number can be used; otherwise the APK message key.
  static String? validate(
    String value,
    Iterable<CsuMasterDataRecord> records,
  ) => validateStatus(status(value, records));

  /// [validate] for a status already looked up, e.g. with
  /// `CsuMasterData.chequeStatus`.
  static String? validateStatus(String status) {
    final state = status.toLowerCase();
    if (state == 'used') return usedMessage;
    if (state == 'cancel') return cancelledMessage;
    if (state.isEmpty) return unknownMessage;
    return null;
  }
}
