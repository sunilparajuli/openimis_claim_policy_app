import 'package:flutter_test/flutter_test.dart';
import 'package:openimis_claim_policy_app/feature/home/providers/home_dashboard_counts_provider.dart';

void main() {
  test('claim counts use the APK status groups', () {
    final counts = ClaimDashboardCounts.fromRows([
      {'Status': 'Entered', 'Amount': 3},
      {'Status': 'Accepted', 'Amount': '5'},
      {'Status': 'Rejected', 'Amount': 1},
      {'Status': 'Exported', 'Amount': 2},
    ]);
    expect(counts.pending, 3);
    expect(counts.accepted, 5);
    expect(counts.rejected, 1);
  });

  test('claim count query folds Error into Entered', () {
    expect(claimCountsSql, contains('ls.UploadStatus = ?'));
    expect(claimCountsSql, contains('GROUP BY Status'));
  });
}
