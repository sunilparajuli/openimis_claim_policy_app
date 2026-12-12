import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:openimis_claim_policy_app/core/localization/app_localizations.dart';
import 'package:openimis_claim_policy_app/feature/policies/models/policy_renewal.dart';
import 'package:openimis_claim_policy_app/feature/policies/presentation/enrolment_officer_prompt.dart';
import 'package:openimis_claim_policy_app/feature/policies/presentation/policy_renewal_form_page.dart';
import 'package:openimis_claim_policy_app/feature/policies/presentation/widgets/policy_ui.dart';
import 'package:openimis_claim_policy_app/feature/policies/repositories/enrolment_officer_provider.dart';
import 'package:openimis_claim_policy_app/feature/policies/repositories/offline_policy_enrollment_repository.dart';
import 'package:openimis_claim_policy_app/feature/policies/repositories/policy_renewal_repository.dart';
import 'package:openimis_claim_policy_app/feature/shared/widgets/app_widgets.dart';

/// APK `RenewList`: renewals from `GetRenewals` for the logged officer that
/// were not handled on this device, preceded by "Unlisted Renewal Policies".
class PolicyRenewalPage extends ConsumerStatefulWidget {
  const PolicyRenewalPage({super.key});

  @override
  ConsumerState<PolicyRenewalPage> createState() => _PolicyRenewalPageState();
}

class _PolicyRenewalPageState extends ConsumerState<PolicyRenewalPage> {
  List<PolicyRenewal> _renewals = const [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    Future.microtask(_load);
  }

  Future<void> _load() async {
    final officer = await ensureEnrolmentOfficer(context, ref);
    if (!mounted) return;
    if (officer == null) {
      setState(() => _loading = false);
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final handled = await ref
          .read(offlinePolicyEnrollmentRepositoryProvider)
          .handledRenewalIds();
      final renewals = await ref
          .read(policyRenewalRepositoryProvider)
          .fetchRenewals();
      if (!mounted) return;
      final code = officer.code.toLowerCase();
      setState(() {
        _renewals = renewals
            .where(
              (renewal) =>
                  renewal.officerCode?.toLowerCase() == code &&
                  !handled.contains(renewal.id),
            )
            .toList(growable: false);
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '$error';
      });
    }
  }

  Future<void> _open(PolicyRenewal? renewal) async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => PolicyRenewalFormPage(renewal: renewal),
      ),
    );
    if (saved == true && mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final officer = ref.watch(enrolmentOfficerProvider);
    return Scaffold(
      appBar: AppAppBar(
        title: Text(context.tr('Policy Renewal Form')),
        actions: [
          IconButton(
            tooltip: context.tr('Refresh'),
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: AppLoadingIndicator())
          : officer == null
          ? AppEmptyState(
              icon: Icons.badge_outlined,
              message: context.tr('Enrolment officer code'),
              description: context.tr('Please enter Enrolment Officer Code'),
            )
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Card(
                  child: ListTile(
                    leading: const Icon(Icons.playlist_add),
                    title: Text(context.tr('Unlisted Renewal Policies')),
                    subtitle: Text(context.tr('Renew Your Policy')),
                    onTap: () => _open(null),
                  ),
                ),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: AppErrorMessage(message: _error!),
                  ),
                for (final renewal in _renewals)
                  Card(
                    child: ListTile(
                      leading: const Icon(Icons.autorenew),
                      title: Text('${renewal.chfId} • ${renewal.fullName}'),
                      subtitle: Text(
                        [
                          '${renewal.productCode ?? ''} : ${renewal.productName ?? ''}',
                          renewal.villageName ?? '',
                          policyDisplayDate(renewal.renewalPromptDate),
                        ].where((part) => part.isNotEmpty).join('\n'),
                      ),
                      onTap: () => _open(renewal),
                    ),
                  ),
              ],
            ),
    );
  }
}
