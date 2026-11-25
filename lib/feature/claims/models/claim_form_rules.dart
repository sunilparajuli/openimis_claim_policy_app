import 'package:openimis_claim_policy_app/feature/claims/models/claim_program.dart';
import 'package:openimis_claim_policy_app/feature/claims/models/claim_service_item_model.dart';
import 'package:openimis_claim_policy_app/feature/claims/models/claim_submission_model.dart';
import 'package:openimis_claim_policy_app/feature/claims/models/diagnosis_model.dart';

/// Claim form rules of the Cameroon Claims CSU APK 2.4.5 (`ClaimActivity`).
/// Messages are the APK English strings; the UI translates them.
abstract final class ClaimFormRules {
  /// `etClaimCode` validation: the typed suffix is at most 7 characters
  /// (the input itself accepts 8, `maxLength` of the layout).
  static const claimCodeMaxLength = 7;
  static const claimCodeInputMaxLength = 8;

  /// Layout `maxLength` of the insuree number; no minimum in APK 2.4.5.
  static const insureeNumberMaxLength = 20;

  /// Layout `maxLength` of the facility and administrator codes.
  static const facilityCodeMaxLength = 8;

  /// Locked prefix of ordinary programmes: `HF.YEAR.PROG.`. `year` and
  /// `programCode` stay empty until a date / programme is chosen, as in the
  /// APK.
  static String claimPrefix({
    required String healthFacilityCode,
    required String year,
    required String programCode,
  }) => '$healthFacilityCode.$year.$programCode.';

  /// APK `isValidData()` followed by `isValidDiagnosis()`; returns the first
  /// failing message, or `null` when the claim can be saved.
  static String? validate({
    required String healthFacilityCode,
    required String claimAdminCode,
    required bool claimAdminMandatory,
    required String claimCodeSuffix,
    required String insureeNumber,
    required DateTime? startDate,
    required DateTime? endDate,
    required Diagnosis? diagnosis,
    required ClaimProgram? program,
    required bool Function(ClaimProgram program) isKnownProgram,
    required bool Function(Diagnosis diagnosis) isKnownDiagnosis,
    required String claimPrefix,
    required ClaimVisitType? visitType,
    required int serviceCount,
    required int itemCount,
    required String testNumber,
    required bool? tdr,
    DateTime? now,
  }) {
    if (healthFacilityCode.isEmpty) return 'Please enter Health Facility Code';
    if (claimAdminMandatory && claimAdminCode.isEmpty) {
      return 'Please enter Claim Admin Code';
    }
    if (claimCodeSuffix.isEmpty) return 'Please enter Claim Code';
    if (insureeNumber.isEmpty) return 'Please enter the insuree number';
    if (startDate == null) return 'Please enter Start Date';
    if (endDate == null) return 'Please enter End Date';
    final today = _dateOnly(now ?? DateTime.now());
    final start = _dateOnly(startDate);
    final end = _dateOnly(endDate);
    if (end.isAfter(today)) {
      return 'End date cannot be later than the current date.';
    }
    if (start.isAfter(end)) {
      return 'End date cannot be smaller than the Start date.';
    }
    if (diagnosis == null) return 'Please select diagnoses.';
    if (program == null) return 'Please select program.';
    if (!isKnownProgram(program)) return 'Invalid program';
    if (claimPrefix.isEmpty) return 'Please enter the cheque number';
    if (claimCodeSuffix.length > claimCodeMaxLength) {
      return 'The claim code must contain maximum 7 characters';
    }
    if (visitType == null) return 'Please select visit type.';
    if (serviceCount + itemCount == 0) {
      return 'Please select at least one item or service to submit the claim.';
    }
    if (program.isPal) {
      if (testNumber.isEmpty) return 'Enter the test number';
      if (tdr == null) return 'Check the TDR result';
    }
    if (!isKnownDiagnosis(diagnosis)) return 'Invalid disease code';
    return null;
  }

  /// Sub-service / sub-item quantity rule of `CustomAdapter`. Returns the
  /// accepted quantity and, when it was corrected, the APK message key
  /// (`qtyAlert` / `qtyAlertAsk`) to show followed by the maximum.
  static ({int quantity, String? message}) packageQuantity({
    required String packageType,
    required int requested,
    required int maxQuantity,
  }) {
    if (packageType == ServicePackageType.flexible && requested > maxQuantity) {
      return (
        quantity: maxQuantity,
        message: 'The maximum quantity for this product is',
      );
    }
    if (packageType == ServicePackageType.package &&
        requested != maxQuantity &&
        requested != 0) {
      return (
        quantity: maxQuantity,
        message: 'The allowed quantity for this product is',
      );
    }
    return (quantity: requested, message: null);
  }

  static DateTime _dateOnly(DateTime value) =>
      DateTime(value.year, value.month, value.day);
}
