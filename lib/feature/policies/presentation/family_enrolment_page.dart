import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:openimis_claim_policy_app/core/localization/app_localizations.dart';
import 'package:openimis_claim_policy_app/core/monitoring/error_reporting.dart';
import 'package:openimis_claim_policy_app/feature/policies/data/offline/policy_enrollment_database.dart';
import 'package:openimis_claim_policy_app/feature/policies/models/offline_insuree_update.dart';
import 'package:openimis_claim_policy_app/feature/policies/models/offline_policy_enrollment.dart';
import 'package:openimis_claim_policy_app/feature/policies/models/policy_enrollment.dart';
import 'package:openimis_claim_policy_app/feature/policies/presentation/enrolment_officer_prompt.dart';
import 'package:openimis_claim_policy_app/feature/policies/presentation/family_detail_page.dart';
import 'package:openimis_claim_policy_app/feature/policies/presentation/family_form_page.dart';
import 'package:openimis_claim_policy_app/feature/policies/presentation/hiv_insuree_edit_form.dart';
import 'package:openimis_claim_policy_app/feature/policies/presentation/insuree_form_page.dart';
import 'package:openimis_claim_policy_app/feature/policies/presentation/widgets/policy_ui.dart';
import 'package:openimis_claim_policy_app/feature/policies/repositories/enrolment_officer_provider.dart';
import 'package:openimis_claim_policy_app/feature/policies/repositories/offline_policy_enrollment_repository.dart';
import 'package:openimis_claim_policy_app/feature/shared/widgets/app_widgets.dart';

/// APK `Enrollment.html`: local families of the CSU or VIH workflow, with
/// new family (Family -> head Insuree -> FamilyAndInsurees), delete and
/// upload.
class FamilyEnrolmentPage extends ConsumerStatefulWidget {
  const FamilyEnrolmentPage({
    this.application = PolicyApplication.csu,
    super.key,
  });

  final PolicyApplication application;

  @override
  ConsumerState<FamilyEnrolmentPage> createState() =>
      _FamilyEnrolmentPageState();
}

class _FamilyEnrolmentPageState extends ConsumerState<FamilyEnrolmentPage> {
  final _searchController = TextEditingController();
  String _searchQuery = '';
  bool _syncing = false;
  List<PolicyEnrollmentRecord> _records = const [];

  @override
  void initState() {
    super.initState();
    ErrorReporting.setWorkflow(
      widget.application == PolicyApplication.hiv
          ? AppWorkflow.policiesHiv
          : AppWorkflow.policiesCsu,
    );
    Future.microtask(_reload);
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _reload() async {
    final records = await ref
        .read(offlinePolicyEnrollmentRepositoryProvider)
        .pending();
    if (!mounted) return;
    setState(() {
      _records = records
          .where(
            (record) => record.enrollment.application == widget.application,
          )
          .toList(growable: false);
    });
  }

  Future<void> _syncPending() async {
    if (_syncing) return;
    setState(() => _syncing = true);
    final result = await ref
        .read(offlinePolicyEnrollmentRepositoryProvider)
        .synchronize();
    await _reload();
    if (!mounted) return;
    setState(() => _syncing = false);
    final lines = [
      '${result.synced} ${context.tr('synchronized')}, '
          '${result.failed} ${context.tr('failed')}.',
      for (final message in result.messages)
        '[${message.chfId}] ${context.trMessage(message.message)}'
            '${message.detail == null ? '' : '\n${context.trMessage(message.detail!)}'}',
    ];
    showAppFeedbackDialog(
      context: context,
      type: result.failed == 0
          ? AppFeedbackType.success
          : AppFeedbackType.warning,
      message: lines.join('\n'),
    );
  }

  Future<void> _newFamily() async {
    if (await ensureEnrolmentOfficer(context, ref) == null || !mounted) return;
    final location = await Navigator.of(context).push<FamilyLocation>(
      MaterialPageRoute(
        builder: (_) => FamilyFormPage(application: widget.application),
      ),
    );
    if (location == null || !mounted) return;
    final repository = ref.read(offlinePolicyEnrollmentRepositoryProvider);
    final numbers = await repository.localInsureeNumbers();
    if (!mounted) return;
    final head = await Navigator.of(context).push<PolicyInsureeDraft>(
      MaterialPageRoute(
        builder: (_) => InsureeFormPage(
          application: widget.application,
          isHead: true,
          otherNumbers: numbers,
        ),
      ),
    );
    if (head == null || !mounted) return;
    final now = DateTime.now();
    final enrollment = OfflinePolicyEnrollment(
      id: '${widget.application.name}-${now.microsecondsSinceEpoch}',
      family: PolicyFamilyDraft(
        application: widget.application,
        locationId: location.villageId,
        regionId: location.regionId,
        districtId: location.districtId,
        wardId: location.wardId,
        head: head,
      ),
      members: const [],
      policies: const [],
      createdAt: now,
    );
    await repository.save(enrollment);
    if (!mounted) return;
    await _open(enrollment);
  }

  Future<void> _open(OfflinePolicyEnrollment enrollment) async {
    if (await ensureEnrolmentOfficer(context, ref) == null || !mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => FamilyDetailPage(enrollment: enrollment),
      ),
    );
    await _reload();
  }

  Future<void> _delete(OfflinePolicyEnrollment enrollment) async {
    final confirmed = await showPolicyChoiceSheet<bool>(
      context: context,
      message:
          'Delete this family and all its insurees, policies and contributions?',
      choices: const [
        PolicyChoice('Cancel', false),
        PolicyChoice('Delete', true, primary: true),
      ],
    );
    if (confirmed != true || !mounted) return;
    await ref
        .read(offlinePolicyEnrollmentRepositoryProvider)
        .delete(enrollment.id);
    await _reload();
  }

  Future<void> _showEditHivInsureeDialog() async {
    final update = await showAppBottomSheet<OfflineInsureeUpdate>(
      context: context,
      heightFactor: 0.8,
      builder: (_) => const HivInsureeEditForm(),
    );
    if (update == null || !mounted) return;
    await ref
        .read(offlinePolicyEnrollmentRepositoryProvider)
        .saveInsureeUpdate(update);
    if (!mounted) return;
    showAppFeedbackDialog(
      context: context,
      type: AppFeedbackType.success,
      message: context.tr(
        'Beneficiary changes saved offline and ready to synchronize.',
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(policyMasterDataProvider);
    final officer = ref.watch(enrolmentOfficerProvider);
    final query = _searchQuery.toLowerCase();
    final filtered = _records
        .where(
          (record) =>
              query.isEmpty ||
              record.enrollment.insurees.any(
                (insuree) =>
                    insuree.normalizedChfId.toLowerCase().contains(query),
              ) ||
              (data
                          ?.location(record.enrollment.family.locationId)
                          ?.name
                          .toLowerCase() ??
                      '')
                  .contains(query),
        )
        .toList(growable: false);

    return Scaffold(
      appBar: AppAppBar(
        title: Text(
          widget.application == PolicyApplication.hiv
              ? context.tr('HIV Enrolment')
              : context.tr('CSU Family Enrolment'),
        ),
        actions: [
          if (widget.application == PolicyApplication.hiv)
            IconButton(
              tooltip: context.tr('Edit HIV beneficiary'),
              onPressed: _showEditHivInsureeDialog,
              icon: const Icon(Icons.manage_accounts_outlined),
            ),
        ],
      ),
      body: Column(
        children: [
          if (officer != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: Row(
                children: [
                  const Icon(Icons.badge_outlined, size: 18),
                  const SizedBox(width: 8),
                  Expanded(child: Text('${officer.code} - ${officer.name}')),
                ],
              ),
            ),
          Padding(
            padding: const EdgeInsets.all(16.0),
            child: AppTextField(
              controller: _searchController,
              decoration: InputDecoration(
                hintText: context.tr(
                  'Search family by head name, card number, village...',
                ),
                prefixIcon: const Icon(Icons.search),
                suffixIcon: _searchQuery.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.clear),
                        onPressed: () {
                          _searchController.clear();
                          setState(() => _searchQuery = '');
                        },
                      )
                    : null,
              ),
              onChanged: (val) => setState(() => _searchQuery = val.trim()),
            ),
          ),
          Expanded(
            child: filtered.isEmpty
                ? AppEmptyState(
                    icon: _searchQuery.isEmpty
                        ? Icons.family_restroom_outlined
                        : Icons.search_off_rounded,
                    message: context.tr(
                      _searchQuery.isEmpty
                          ? 'No enrolled families available'
                          : 'No families match your search',
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    itemCount: filtered.length,
                    itemBuilder: (context, index) {
                      final record = filtered[index];
                      final enrollment = record.enrollment;
                      final failed =
                          record.status == PolicyEnrollmentDatabase.statusError;
                      return Card(
                        margin: const EdgeInsets.only(bottom: 12),
                        child: ListTile(
                          onTap: () => _open(enrollment),
                          leading: const Icon(Icons.family_restroom_outlined),
                          title: Text(enrollment.family.head.normalizedChfId),
                          subtitle: Text(
                            [
                              data
                                      ?.location(enrollment.family.locationId)
                                      ?.name ??
                                  '',
                              '${enrollment.insurees.length} ${context.tr('Insurees')}',
                              '${enrollment.policies.length} ${context.tr('Policies')}',
                              if (failed && record.error != null) record.error!,
                            ].join(' • '),
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              AppStatusBadge(
                                label: context.tr(record.status),
                                tone: failed
                                    ? AppStatusTone.danger
                                    : AppStatusTone.info,
                              ),
                              IconButton(
                                tooltip: context.tr('Delete'),
                                onPressed: () => _delete(enrollment),
                                icon: const Icon(Icons.delete_outline),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
      // Sync sits next to Enrol Family (not in the app bar) so it is clear
      // that it sends the households listed here.
      // Sync on the left edge, Enrol Family on the right edge.
      floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
      floatingActionButton: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            // Each button shrinks on narrow screens instead of overflowing.
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: FloatingActionButton.extended(
                  heroTag: 'family_sync',
                  tooltip: context.tr('Synchronize'),
                  onPressed: _syncing ? null : _syncPending,
                  icon: _syncing
                      ? const SizedBox.square(
                          dimension: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.cloud_upload_outlined),
                  label: Text(
                    _records.isEmpty
                        ? context.tr('Sync')
                        : '${context.tr('Sync')} (${_records.length})',
                  ),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: FloatingActionButton.extended(
                  heroTag: 'family_enrol',
                  onPressed: _newFamily,
                  icon: const Icon(Icons.add),
                  label: Text(context.tr('Enrol Family')),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
