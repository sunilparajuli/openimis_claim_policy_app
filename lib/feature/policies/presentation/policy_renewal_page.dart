import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:openimis_claim_policy_app/core/localization/app_localizations.dart';
import 'package:openimis_claim_policy_app/feature/policies/data/offline/policy_enrollment_database.dart';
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

  /// The server has no renewal list (see [PolicyRenewalsUnavailable]).
  bool _unavailable = false;

  /// Renewals saved on this device and not yet sent to the server.
  List<PolicyRenewalRecord> _saved = const [];
  bool _syncing = false;

  Future<void> _loadSaved() async {
    final saved = await ref
        .read(offlinePolicyEnrollmentRepositoryProvider)
        .pendingRenewals();
    if (mounted) setState(() => _saved = saved);
  }

  Future<void> _deleteSaved(PolicyRenewalRecord record) async {
    final confirmed = await showAppConfirmationSheet(
      context: context,
      title: context.tr('Delete renewal'),
      message: context.tr(
        'Delete this renewal saved on the device? It will not be sent.',
      ),
      confirmLabel: context.tr('Delete'),
      cancelLabel: context.tr('No'),
      destructive: true,
      icon: Icons.delete_outline,
    );
    if (confirmed != true || !mounted) return;
    await ref
        .read(offlinePolicyEnrollmentRepositoryProvider)
        .deleteRenewal(record.renewal.id);
    // A listed renewal is offered again once its saved copy is gone.
    if (mounted) await _load();
  }

  /// Sends the saved renewals (the same queue the enrolment Synchronize
  /// button sends) and shows the per-insuree result.
  Future<void> _syncSaved() async {
    if (_syncing) return;
    setState(() => _syncing = true);
    final result = await ref
        .read(offlinePolicyEnrollmentRepositoryProvider)
        .synchronize();
    await _loadSaved();
    if (!mounted) return;
    setState(() => _syncing = false);
    showAppFeedbackDialog(
      context: context,
      type: result.failed == 0
          ? AppFeedbackType.success
          : AppFeedbackType.warning,
      message: [
        '${result.synced} ${context.tr('synchronized')}, '
            '${result.failed} ${context.tr('failed')}.',
        for (final message in result.messages)
          '[${message.chfId}] ${context.trMessage(message.message)}'
              '${message.detail == null ? '' : '\n${context.trMessage(message.detail!)}'}',
      ].join('\n'),
    );
  }

  @override
  void initState() {
    super.initState();
    Future.microtask(_load);
  }

  Future<void> _load() async {
    await _loadSaved();
    if (!mounted) return;
    final officer = await ensureEnrolmentOfficer(context, ref);
    if (!mounted) return;
    if (officer == null) {
      setState(() => _loading = false);
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
      _unavailable = false;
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
    } on PolicyRenewalsUnavailable {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _renewals = const [];
        _unavailable = true;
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
    if (mounted) await _loadSaved();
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
                if (_saved.isNotEmpty) ...[
                  AppSectionHeader(
                    padding: const EdgeInsets.fromLTRB(4, 16, 4, 8),
                    title:
                        '${context.tr('Saved on this device')} (${_saved.length})',
                    subtitle: context.tr('Waiting to be sent to the server'),
                  ),
                  for (final record in _saved)
                    _SavedRenewalCard(
                      record,
                      onDelete: _syncing ? null : () => _deleteSaved(record),
                    ),
                  const SizedBox(height: 8),
                  AppButton(
                    variant: AppButtonVariant.primary,
                    expanded: true,
                    isLoading: _syncing,
                    onPressed: _syncSaved,
                    icon: const Icon(Icons.cloud_upload_outlined),
                    label: Text(context.tr('Synchronize')),
                  ),
                  const SizedBox(height: 8),
                ],
                if (_unavailable)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: AppEmptyState(
                      icon: Icons.cloud_off_outlined,
                      message: context.tr('No renewals from this server'),
                      description: context.tr(
                        PolicyRenewalsUnavailable.message,
                      ),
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

/// A renewal saved on the device: insuree, product, receipt and sync state.
class _SavedRenewalCard extends StatelessWidget {
  const _SavedRenewalCard(this.record, {this.onDelete});

  final PolicyRenewalRecord record;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final renewal = record.renewal;
    final failed = record.status == PolicyEnrollmentDatabase.statusError;
    return Card(
      child: ListTile(
        leading: Icon(
          renewal.discontinue ? Icons.block : Icons.autorenew,
          color: failed ? Theme.of(context).colorScheme.error : null,
        ),
        title: Text(renewal.chfId),
        subtitle: Text(
          [
            if (renewal.discontinue)
              context.tr('Discontinue')
            else
              [
                renewal.productCode,
                renewal.receiptNo,
                renewal.amount,
              ].where((part) => part.isNotEmpty).join(' • '),
            policyDisplayDate(renewal.date),
            if (failed && record.error != null) record.error!,
          ].where((part) => part.isNotEmpty).join('\n'),
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppStatusBadge(
              label: context.tr(failed ? 'Error' : 'Pending'),
              tone: failed ? AppStatusTone.danger : AppStatusTone.warning,
            ),
            IconButton(
              tooltip: context.tr('Delete'),
              onPressed: onDelete,
              icon: const Icon(Icons.delete_outline),
            ),
          ],
        ),
      ),
    );
  }
}
