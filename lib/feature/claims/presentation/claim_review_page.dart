import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:openimis_claim_policy_app/core/localization/app_localizations.dart';
import 'package:openimis_claim_policy_app/feature/claims/models/claim_submission_model.dart';
import 'package:openimis_claim_policy_app/feature/claims/models/remote_claim.dart';
import 'package:openimis_claim_policy_app/feature/claims/presentation/claim_wizard_page.dart';
import 'package:openimis_claim_policy_app/feature/shared/widgets/app_widgets.dart';

/// APK `ClaimReview`: Claim / Items / Services of a retrieved claim, with
/// **Restore** (hidden for claims that were already restored, `@` prefix).
class ClaimReviewPage extends ConsumerWidget {
  const ClaimReviewPage({super.key, required this.claim});

  final RemoteClaim claim;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    String date(DateTime? value) =>
        value == null ? '' : value.toIso8601String().substring(0, 10);
    String text(Object? value) => value?.toString() ?? '';
    final visitType = ClaimVisitType.fromCode(claim.visitType);
    final details = <(String, String)>[
      ('Health Facility Code', claim.healthFacilityCode),
      ('Health Facility', claim.healthFacilityName),
      ('Insurance No', claim.insureeChfId),
      ('Patient Name', claim.patientName),
      ('Claim Code', claim.code),
      ('Program', claim.programName),
      ('Main Dg', claim.mainDiagnosis),
      for (var index = 0; index < claim.secondaryDiagnoses.length; index++)
        ('Sec Dg ${index + 1}', claim.secondaryDiagnoses[index]),
      ('Claim Date', date(claim.dateClaimed)),
      ('Visit Date From', date(claim.dateFrom)),
      ('Visit Date To', date(claim.dateTo)),
      (
        'Visit Type',
        visitType == null ? text(claim.visitType) : context.tr(visitType.label),
      ),
      ('Guarantee No', text(claim.guaranteeId)),
      ('Claimed', text(claim.claimed)),
      ('Approved', text(claim.approved)),
      (
        'Claim Status',
        claim.status == null ? '' : context.tr(claim.status!.label),
      ),
      ('Explanation', text(claim.explanation)),
      ('Adjustment', text(claim.adjustment)),
    ];
    Widget lines(List<RemoteClaimLine> values) => values.isEmpty
        ? Center(child: Text(context.tr('No claim found.')))
        : ListView(
            padding: const EdgeInsets.all(12),
            children: [
              for (final line in values)
                Card(
                  child: ListTile(
                    title: Text('${line.code} — ${line.name}'),
                    subtitle: Text(
                      [
                        '${context.tr('Price')}: ${line.price}',
                        '${context.tr('Quantity')}: ${line.quantityProvided}',
                        if (line.quantityApproved != null)
                          '${context.tr('Approved')}: ${line.quantityApproved}',
                        if (line.priceValuated != null)
                          '${context.tr('Valuated')}: ${line.priceValuated}',
                        if (line.explanation != null)
                          '${context.tr('Explanation')}: ${line.explanation}',
                        if (line.justification != null)
                          '${context.tr('Justification')}: ${line.justification}',
                      ].join('\n'),
                    ),
                  ),
                ),
            ],
          );
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppAppBar(
          title: Text(context.tr('Claim Review')),
          bottom: TabBar(
            labelColor: Colors.white,
            unselectedLabelColor: Colors.white,
            indicatorColor: Colors.white,
            tabs: [
              Tab(text: context.tr('Claim')),
              Tab(text: context.tr('Items')),
              Tab(text: context.tr('Services')),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            ListView(
              padding: const EdgeInsets.all(12),
              children: [
                for (final (label, value) in details)
                  ListTile(
                    dense: true,
                    title: Text(context.tr(label)),
                    subtitle: Text(value),
                  ),
              ],
            ),
            lines(claim.items),
            lines(claim.services),
          ],
        ),
        bottomNavigationBar: claim.isRestored
            ? null
            : SafeArea(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: AppButton(
                    variant: AppButtonVariant.primary,
                    icon: const Icon(Icons.restore),
                    label: Text(context.tr('Restore')),
                    onPressed: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => ClaimWizardPage(restoreFrom: claim),
                      ),
                    ),
                  ),
                ),
              ),
      ),
    );
  }
}
