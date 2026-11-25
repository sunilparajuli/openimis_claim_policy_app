import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:openimis_claim_policy_app/core/localization/app_localizations.dart';
import 'package:openimis_claim_policy_app/feature/policies/models/offline_policy_enrollment.dart';
import 'package:openimis_claim_policy_app/feature/policies/models/policy_enrollment.dart';
import 'package:openimis_claim_policy_app/feature/policies/models/policy_insuree_rules.dart';
import 'package:openimis_claim_policy_app/feature/policies/models/policy_master_data.dart';
import 'package:openimis_claim_policy_app/feature/policies/presentation/family_form_page.dart';
import 'package:openimis_claim_policy_app/feature/policies/presentation/insuree_form_page.dart';
import 'package:openimis_claim_policy_app/feature/policies/presentation/policy_form_page.dart';
import 'package:openimis_claim_policy_app/feature/policies/presentation/premium_form_page.dart';
import 'package:openimis_claim_policy_app/feature/policies/presentation/widgets/policy_ui.dart';
import 'package:openimis_claim_policy_app/feature/policies/repositories/enrolment_officer_provider.dart';
import 'package:openimis_claim_policy_app/feature/policies/repositories/offline_policy_enrollment_repository.dart';
import 'package:openimis_claim_policy_app/feature/shared/widgets/app_widgets.dart';

/// APK `FamilyAndInsurees.html` + `FamilyPolicies.html` + `PolicyPremium.html`
/// for one local family: insurees (add, delete except the head), policies
/// (add, edit, delete, payment) and their contributions (add, edit, delete).
class FamilyDetailPage extends ConsumerStatefulWidget {
  const FamilyDetailPage({required this.enrollment, super.key});

  final OfflinePolicyEnrollment enrollment;

  @override
  ConsumerState<FamilyDetailPage> createState() => _FamilyDetailPageState();
}

class _FamilyDetailPageState extends ConsumerState<FamilyDetailPage> {
  late OfflinePolicyEnrollment _enrollment = widget.enrollment;

  Future<void> _store(OfflinePolicyEnrollment next) async {
    await ref.read(offlinePolicyEnrollmentRepositoryProvider).save(next);
    if (!mounted) return;
    setState(() => _enrollment = next);
  }

  Future<void> _editLocation() async {
    final location = await Navigator.of(context).push<FamilyLocation>(
      MaterialPageRoute(
        builder: (_) => FamilyFormPage(
          application: _enrollment.application,
          initial: _enrollment.family,
        ),
      ),
    );
    if (location == null || !mounted) return;
    await _store(
      _enrollment.copyWith(
        family: _enrollment.family.copyWith(
          locationId: location.villageId,
          regionId: location.regionId,
          districtId: location.districtId,
          wardId: location.wardId,
        ),
      ),
    );
  }

  Future<void> _addMember() async {
    final numbers = await ref
        .read(offlinePolicyEnrollmentRepositoryProvider)
        .localInsureeNumbers();
    if (!mounted) return;
    final member = await Navigator.of(context).push<PolicyInsureeDraft>(
      MaterialPageRoute(
        builder: (_) => InsureeFormPage(
          application: _enrollment.application,
          isHead: false,
          otherNumbers: numbers,
        ),
      ),
    );
    if (member == null || !mounted) return;
    // APK getFamilyPolicy: product of the family's first policy.
    final policy = _enrollment.policies.firstOrNull;
    final product = policy == null
        ? null
        : ref
              .read(policyMasterDataProvider)
              ?.products
              .where((item) => item.id == policy.productId)
              .firstOrNull;
    final exceeded =
        product != null && _enrollment.insurees.length >= product.memberCount;
    try {
      await _store(_enrollment.withMember(member));
    } on FormatException catch (error) {
      if (mounted) await showPolicyMessage(context, error.message);
      return;
    }
    if (exceeded && mounted) {
      await showPolicyMessage(
        context,
        'Policies with the following enrolment dates have reached to their maximum number of members count and therefore this insuree will not be covered by these policies however the insuree is added to the family :',
      );
    }
  }

  Future<bool> _confirm(String message) async =>
      await showPolicyChoiceSheet<bool>(
        context: context,
        message: message,
        choices: const [
          PolicyChoice('Cancel', false),
          PolicyChoice('Ok', true, primary: true),
        ],
      ) ==
      true;

  Future<void> _deleteMember(int index) async {
    if (!await _confirm('Delete this insuree?')) return;
    await _store(_enrollment.withoutMember(index));
  }

  Future<void> _policy({int? index}) async {
    final policy = await Navigator.of(context).push<PolicyDraft>(
      MaterialPageRoute(
        builder: (_) =>
            PolicyFormPage(enrollment: _enrollment, policyIndex: index),
      ),
    );
    if (policy == null || !mounted) return;
    await _store(_enrollment.withPolicy(policy, replace: index));
  }

  Future<void> _deletePolicy(int index) async {
    if (!await _confirm(
      'Deleting the policy also deletes its contributions. Continue?',
    )) {
      return;
    }
    await _store(_enrollment.withoutPolicy(index));
  }

  Future<void> _premium(int policyIndex, {int? premiumIndex}) async {
    final policy = await Navigator.of(context).push<PolicyDraft>(
      MaterialPageRoute(
        builder: (_) => PremiumFormPage(
          enrollment: _enrollment,
          policyIndex: policyIndex,
          premiumIndex: premiumIndex,
        ),
      ),
    );
    if (policy == null || !mounted) return;
    await _store(_enrollment.withPolicy(policy, replace: policyIndex));
  }

  Future<void> _deletePremium(int policyIndex, int premiumIndex) async {
    if (!await _confirm('Delete this contribution?')) return;
    final policy = _enrollment.policies[policyIndex];
    await _store(
      _enrollment.withPolicy(
        policy.copyWith(
          premiums: List.unmodifiable(
            [...policy.premiums]..removeAt(premiumIndex),
          ),
        ),
        replace: policyIndex,
      ),
    );
  }

  String _locationLabel(PolicyMasterData? data) {
    final family = _enrollment.family;
    final names = [
      data?.location(family.locationId)?.name,
      data?.location(family.wardId)?.name,
      data?.location(family.districtId)?.name,
      data?.location(family.regionId)?.name,
    ].whereType<String>();
    return names.join(', ');
  }

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(policyMasterDataProvider);
    final showPayment = data?.rules.showPaymentOption ?? true;
    final relations = {
      for (final option in data?.relations ?? const <PolicyOption<int>>[])
        option.value: option.label,
    };
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppAppBar(title: Text(context.tr('Family And Insurees'))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: ListTile(
              leading: const Icon(Icons.place_outlined),
              title: Text(_enrollment.family.head.normalizedChfId),
              subtitle: Text(_locationLabel(data)),
              trailing: const Icon(Icons.edit_outlined),
              onTap: _editLocation,
            ),
          ),
          const SizedBox(height: 16),
          AppSectionHeader(title: context.tr('Insurees')),
          for (var i = 0; i < _enrollment.insurees.length; i++)
            _insureeTile(i, relations),
          AppButton(
            variant: AppButtonVariant.secondary,
            expanded: true,
            onPressed: _addMember,
            icon: const Icon(Icons.person_add_alt_1_rounded),
            label: Text(context.tr('Add Member')),
          ),
          const SizedBox(height: 24),
          AppSectionHeader(title: context.tr('Policies')),
          for (var i = 0; i < _enrollment.policies.length; i++)
            Card(
              margin: const EdgeInsets.only(bottom: 12),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '${_enrollment.policies[i].productCode ?? ''} - '
                            '${_enrollment.policies[i].productName ?? ''}',
                            style: theme.textTheme.titleSmall,
                          ),
                        ),
                        IconButton(
                          tooltip: context.tr('Edit'),
                          onPressed: () => _policy(index: i),
                          icon: const Icon(Icons.edit_outlined),
                        ),
                        IconButton(
                          tooltip: context.tr('Delete'),
                          onPressed: () => _deletePolicy(i),
                          icon: const Icon(Icons.delete_outline),
                        ),
                      ],
                    ),
                    PolicyValueRow(
                      label: context.tr('Enrolment date'),
                      value: policyDisplayDate(
                        _enrollment.policies[i].enrolmentDate,
                      ),
                    ),
                    PolicyValueRow(
                      label: context.tr('Expire date'),
                      value: policyDisplayDate(
                        _enrollment.policies[i].expiryDate,
                      ),
                    ),
                    PolicyValueRow(
                      label: context.tr('Policy Value :'),
                      value: policyAmount(_enrollment.policies[i].value),
                    ),
                    PolicyValueRow(
                      label: context.tr('Contribution :'),
                      value: policyAmount(_enrollment.policies[i].contribution),
                    ),
                    if (showPayment) ...[
                      for (
                        var p = 0;
                        p < _enrollment.policies[i].premiums.length;
                        p++
                      )
                        _premiumTile(i, p),
                      AppButton(
                        variant: AppButtonVariant.text,
                        onPressed: () => _premium(i),
                        icon: const Icon(Icons.payments_outlined),
                        label: Text(context.tr('Payment')),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          AppButton(
            variant: AppButtonVariant.secondary,
            expanded: true,
            onPressed: () => _policy(),
            icon: const Icon(Icons.add),
            label: Text(context.tr('Add Policy')),
          ),
        ],
      ),
    );
  }

  Widget _insureeTile(int index, Map<int, String> relations) {
    final insuree = _enrollment.insurees[index];
    final isHead = index == 0;
    final details = [
      if (isHead) context.tr('Head of family'),
      if (!isHead && insuree.relationshipId != null)
        relations[insuree.relationshipId] ?? '${insuree.relationshipId}',
      if (insuree.genderId.isNotEmpty) insuree.genderId,
      if (insuree.dateOfBirth != null) policyDisplayDate(insuree.dateOfBirth),
    ];
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      shape: isHead
          ? RoundedRectangleBorder(
              side: BorderSide(color: Theme.of(context).colorScheme.primary),
              borderRadius: BorderRadius.circular(12),
            )
          : null,
      child: ListTile(
        title: Text(insuree.normalizedChfId),
        subtitle: Text(details.join(' • ')),
        trailing: IconButton(
          tooltip: context.tr('Delete'),
          icon: const Icon(Icons.delete_outline),
          onPressed: isHead
              ? () => showPolicyMessage(
                  context,
                  PolicyInsureeRules.headCannotBeDeleted,
                )
              : () => _deleteMember(index - 1),
        ),
      ),
    );
  }

  Widget _premiumTile(int policyIndex, int premiumIndex) {
    final premium = _enrollment.policies[policyIndex].premiums[premiumIndex];
    final type = switch (premium.payType) {
      'C' => context.tr('Cash'),
      'M' => context.tr('Mobile Phone'),
      'B' => context.tr('Bank Transfer'),
      _ => premium.payType,
    };
    return ListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      leading: Icon(
        premium.isPhotoFee ? Icons.photo_camera_outlined : Icons.receipt_long,
      ),
      title: Text('${policyAmount(premium.amount)} • ${premium.receipt}'),
      subtitle: Text('${policyDisplayDate(premium.payDate)} • $type'),
      onTap: () => _premium(policyIndex, premiumIndex: premiumIndex),
      trailing: IconButton(
        tooltip: context.tr('Delete'),
        icon: const Icon(Icons.delete_outline),
        onPressed: () => _deletePremium(policyIndex, premiumIndex),
      ),
    );
  }
}
