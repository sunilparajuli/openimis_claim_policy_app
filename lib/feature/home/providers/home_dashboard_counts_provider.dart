import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:openimis_claim_policy_app/feature/claims/data/offline/claim_sqlite_database.dart';
import 'package:openimis_claim_policy_app/feature/claims/repositories/offline_claim_repository.dart';
import 'package:openimis_claim_policy_app/feature/policies/data/offline/policy_enrollment_database.dart';

/// Home dashboard of the Claims APK (`SQLHandler.getClaimCounts`): local
/// claims grouped by their latest upload status. A claim without status, or
/// whose latest status is `Error`, counts as entered (pending).
class ClaimDashboardCounts {
  const ClaimDashboardCounts({
    required this.accepted,
    required this.rejected,
    required this.pending,
  });

  final int accepted;
  final int rejected;
  final int pending;

  static ClaimDashboardCounts fromRows(List<Map<String, Object?>> rows) {
    final counts = <String, int>{};
    for (final row in rows) {
      final status = row['Status']?.toString() ?? '';
      counts[status] =
          (counts[status] ?? 0) +
          (int.tryParse(row['Amount']?.toString() ?? '') ?? 0);
    }
    return ClaimDashboardCounts(
      accepted: counts[ClaimSqliteDatabase.statusAccepted] ?? 0,
      rejected: counts[ClaimSqliteDatabase.statusRejected] ?? 0,
      pending: counts[ClaimSqliteDatabase.statusEntered] ?? 0,
    );
  }
}

/// Home page of the Policies APKs (`Home.js`): families, insurees,
/// policies and premiums stored on the device, plus edited families and
/// insurees waiting for upload.
class PolicyDashboardCounts {
  const PolicyDashboardCounts({
    required this.families,
    required this.editedFamilies,
    required this.insurees,
    required this.editedInsurees,
    required this.policies,
    this.premiums,
    this.premiumAmount,
  });

  final int families;
  final int editedFamilies;
  final int insurees;
  final int editedInsurees;
  final int policies;

  /// Null until the offline queue stores premiums.
  final int? premiums;
  final double? premiumAmount;
}

/// APK claim-count query (`SQLHandler.getClaimCounts`).
const claimCountsSql =
    '''
WITH LatestStatus AS (
  SELECT ClaimUUID, UploadStatus, MAX(UploadDate)
  FROM ${ClaimSqliteDatabase.tblClaimUploadStatus} GROUP BY ClaimUUID
)
SELECT
  CASE WHEN ls.UploadStatus IS NULL OR ls.UploadStatus = ?
    THEN ? ELSE ls.UploadStatus END AS Status,
  count(*) AS Amount
FROM ${ClaimSqliteDatabase.tblClaimDetails} cd
LEFT JOIN LatestStatus ls ON cd.ClaimUUID = ls.ClaimUUID
GROUP BY Status''';

final claimDashboardCountsProvider =
    FutureProvider.autoDispose<ClaimDashboardCounts?>((ref) async {
      try {
        final counts = await ref.watch(claimStatusCountsProvider.future);
        return ClaimDashboardCounts(
          accepted: counts.accepted,
          rejected: counts.rejected,
          pending: counts.pending,
        );
      } catch (error) {
        debugPrint('[HomeDashboard] claim counts unavailable: $error');
        return null;
      }
    });

final policyDashboardCountsProvider =
    FutureProvider.autoDispose<PolicyDashboardCounts?>((ref) async {
      try {
        final database = PolicyEnrollmentDatabase.instance;
        final enrolments = await database.pending();
        final updates = await database.pendingInsureeUpdates();
        return PolicyDashboardCounts(
          families: enrolments.length,
          insurees: enrolments.fold(
            0,
            (sum, record) => sum + 1 + record.enrollment.members.length,
          ),
          policies: enrolments.fold(
            0,
            (sum, record) => sum + record.enrollment.policies.length,
          ),
          // APK getTotalPremium / getSumPremium (local premiums).
          premiums: enrolments.fold<int>(
            0,
            (sum, record) => sum + record.enrollment.premiums.length,
          ),
          premiumAmount: enrolments.fold<double>(
            0,
            (sum, record) =>
                sum +
                record.enrollment.premiums.fold<double>(
                  0,
                  (total, premium) => total + premium.amount.toDouble(),
                ),
          ),
          editedInsurees: updates.length,
          editedFamilies: updates
              .map(
                (record) =>
                    record.update.insuree.familyId?.toString() ??
                    record.update.id,
              )
              .toSet()
              .length,
        );
      } catch (error) {
        debugPrint('[HomeDashboard] policy counts unavailable: $error');
        return null;
      }
    });
