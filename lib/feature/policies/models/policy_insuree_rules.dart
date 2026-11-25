import 'package:openimis_claim_policy_app/core/utils/insuree_number.dart';
import 'package:openimis_claim_policy_app/feature/policies/models/policy_enrollment.dart';

/// Insuree form checks of the APK `Insuree.html` (`isFormValidated`,
/// `isValidCsuNumber`; the VIH build's variant rejects all-digit numbers).
abstract final class PolicyInsureeRules {
  static const maxNumberLength = 30;
  static const fieldRequired =
      'Please verify all the required fields marked in red border';
  static const invalidCsuNumber =
      'The Csu number must only have numeric characters';
  static const invalidTarvCode =
      "The TarvCode can't only have numeric characters";
  static const numberExists = 'Member with this Insuree number already exists';
  static const headCannotBeDeleted =
      'You can not delete the head of the family.';

  static final _digits = RegExp(r'^\p{Nd}+$', unicode: true);

  /// APK `isFormValidated`: empty or `== 0` (JavaScript loose equality).
  static bool isBlank(String value) {
    final text = value.trim();
    return text.isEmpty || num.tryParse(text) == 0;
  }

  /// Returns the APK message for an invalid insurance number, or null.
  ///
  /// [otherNumbers] are the numbers of every other insuree stored locally
  /// (APK `SELECT InsureeId FROM tblInsuree WHERE Trim(CHFID) = ?`).
  static String? validateNumber(
    PolicyApplication application,
    String value, {
    required Iterable<String> otherNumbers,
  }) {
    final number = InsureeNumber.normalize(value);
    if (isBlank(number) || number.length > maxNumberLength) {
      return fieldRequired;
    }
    if (InsureeNumber.containsInvisibleCharacters(number)) {
      return 'Insurance Number contains invisible characters';
    }
    final numeric = _digits.hasMatch(number);
    if (application == PolicyApplication.csu && !numeric) {
      return invalidCsuNumber;
    }
    if (application == PolicyApplication.hiv && numeric) {
      return invalidTarvCode;
    }
    if (otherNumbers.any((other) => other.trim() == number)) {
      return numberExists;
    }
    return null;
  }
}
