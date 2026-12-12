import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:openimis_claim_policy_app/feature/policies/models/policy_master_data.dart';
import 'package:openimis_claim_policy_app/feature/shared/providers/csu_master_data_provider.dart';
import 'package:openimis_claim_policy_app/feature/shared/providers/user_session_provider.dart';

/// Policy view of the cached master data, or null before the first download.
final policyMasterDataProvider = Provider<PolicyMasterData?>((ref) {
  final snapshot = ref.watch(csuMasterDataProvider).value;
  return snapshot == null ? null : PolicyMasterData(snapshot.data);
});

/// Enrolment officer code entered at the APK start-up prompt.
///
/// The code is kept in the user session (secure storage) so reports can send
/// it as `officerCode`; without a session it lives for the app run, like the
/// APK `Global.OfficerCode`.
final enrolmentOfficerCodeProvider =
    NotifierProvider<EnrolmentOfficerCodeController, String?>(
      EnrolmentOfficerCodeController.new,
    );

class EnrolmentOfficerCodeController extends Notifier<String?> {
  @override
  String? build() {
    final stored = ref.watch(
      userSessionProvider.select(
        (session) => session.value?.enrolmentOfficerCode,
      ),
    );
    return stored == null || stored.isEmpty ? null : stored;
  }

  /// APK `isOfficerCodeValid` + `global.setOfficerCode`: returns false when
  /// the code is not in the downloaded officers.
  Future<bool> configure(String code) async {
    final officer = ref.read(policyMasterDataProvider)?.officerByCode(code);
    if (officer == null) return false;
    state = code.trim();
    await ref
        .read(userSessionProvider.notifier)
        .configureEnrolmentOfficer(code.trim());
    return true;
  }
}

/// The logged enrolment officer (APK `getOfficerId`, `getOfficerLocation`).
final enrolmentOfficerProvider = Provider<PolicyOfficer?>((ref) {
  final code = ref.watch(enrolmentOfficerCodeProvider);
  if (code == null) return null;
  return ref.watch(policyMasterDataProvider)?.officerByCode(code);
});
