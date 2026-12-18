import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:openimis_claim_policy_app/core/localization/app_localizations.dart';
import 'package:openimis_claim_policy_app/core/monitoring/error_reporting.dart';
import 'package:openimis_claim_policy_app/core/utils/insuree_number.dart';
import 'package:openimis_claim_policy_app/feature/claims/presentation/claim_wizard_page.dart';
import 'package:openimis_claim_policy_app/feature/insuree/models/insuree_model.dart';
import 'package:openimis_claim_policy_app/feature/insuree/presentation/insuree_qr_scanner_page.dart';
import 'package:openimis_claim_policy_app/feature/insuree/repositories/insuree_enquiry_service.dart';
import 'package:openimis_claim_policy_app/feature/shared/utils/styles/app_color.dart';
import 'package:openimis_claim_policy_app/feature/shared/widgets/app_widgets.dart';

/// APK `Enquire` / `EnquireActivity`: insurance number (typed or QR),
/// photo, identity and one card per policy with deductions, ceilings and
/// remaining balances. Offline, the last online result is shown.
class InsureeEnquiryPage extends ConsumerStatefulWidget {
  const InsureeEnquiryPage({super.key});

  @override
  ConsumerState<InsureeEnquiryPage> createState() => _InsureeEnquiryPageState();
}

class _InsureeEnquiryPageState extends ConsumerState<InsureeEnquiryPage> {
  final _chfIdController = TextEditingController();
  bool _isLoading = false;
  bool _photoZoomed = false;
  InsureeEnquiryResult? _result;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    ErrorReporting.setWorkflow(AppWorkflow.enquire);
  }

  @override
  void dispose() {
    _chfIdController.dispose();
    super.dispose();
  }

  Future<void> _searchInsuree() async {
    final query = InsureeNumber.normalize(_chfIdController.text);
    final issue = InsureeNumber.validate(query);
    if (issue != null) {
      setState(() {
        _result = null;
        _errorMessage = issue == InsureeNumberIssue.required
            ? context.tr('Please enter Insurance Number')
            : context.tr('Insurance Number contains invisible characters');
      });
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _isLoading = true;
      _errorMessage = null;
      _result = null;
      _photoZoomed = false;
    });

    try {
      final result = await ref
          .read(insureeEnquiryServiceProvider)
          .enquire(query);
      if (!mounted) return;
      setState(() {
        _result = result;
        _errorMessage = result == null
            ? context.tr('Member with this Insuree number does not exist.')
            : null;
        _isLoading = false;
      });
      // APK: the number field is cleared once the policies are listed.
      if (result != null) _chfIdController.clear();
    } catch (error, stackTrace) {
      ErrorReporting.capture(error, stackTrace, workflow: AppWorkflow.enquire);
      if (!mounted) return;
      setState(() {
        _errorMessage = context.tr('Unknown Error.');
        _isLoading = false;
      });
    }
  }

  Future<void> _scanInsuree() async {
    final mpi = await Navigator.push<String>(
      context,
      MaterialPageRoute(builder: (_) => const InsureeQrScannerPage()),
    );
    if (mpi == null || !mounted) return;
    _chfIdController.value = TextEditingValue(
      text: mpi,
      selection: TextSelection.collapsed(offset: mpi.length),
    );
    await _searchInsuree();
  }

  @override
  Widget build(BuildContext context) {
    final hidden = ref.watch(enquiryHiddenFieldsProvider);
    final result = _result;

    return Scaffold(
      appBar: AppAppBar(
        title: Text(AppLocalizations.of(context).insureeVerificationTitle),
      ),
      bottomNavigationBar: _buildActionBar(context),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _buildSearchCard(context),
          const SizedBox(height: 16),
          if (_isLoading)
            const InsureeVerificationShimmer()
          else if (_errorMessage != null)
            AppErrorMessage(message: _errorMessage!)
          else if (result != null) ...[
            if (result.offline) ...[
              AppStatusBadge(
                label: context.tr('Offline mode'),
                tone: AppStatusTone.warning,
                icon: Icons.cloud_off_rounded,
              ),
              const SizedBox(height: 12),
            ],
            _buildIdentityCard(context, result.insuree),
            const SizedBox(height: 16),
            for (final policy in result.insuree.policies) ...[
              _PolicyCard(policy: policy, hiddenFields: hidden),
              const SizedBox(height: 12),
            ],
            if (result.insuree.policies.isEmpty)
              AppEmptyState(
                icon: Icons.policy_outlined,
                message: context.tr('No policies registered.'),
              ),
            const SizedBox(height: 12),
            AppButton(
              variant: AppButtonVariant.primary,
              expanded: true,
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) =>
                      ClaimWizardPage(prefilledInsuree: result.insuree),
                ),
              ),
              icon: const Icon(Icons.add_task),
              label: Text(context.tr('Start New Claim for this Insuree')),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildSearchCard(BuildContext context) {
    return AppFormCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppTextField(
            controller: _chfIdController,
            labelText: context.tr('Insurance Number'),
            prefixIcon: const Icon(Icons.badge_outlined),
            textInputAction: TextInputAction.go,
            onSubmitted: (_) => _searchInsuree(),
          ),
        ],
      ),
    );
  }

  /// Scan QR and Verify, pinned at the bottom like a navigation bar, with the
  /// same style and width.
  Widget _buildActionBar(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: theme.colorScheme.surface,
      elevation: 8,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
          child: Row(
            children: [
              Expanded(
                child: Tooltip(
                  message: context.tr('Scan insuree QR code'),
                  child: AppButton(
                    variant: AppButtonVariant.primary,
                    expanded: true,
                    onPressed: _isLoading ? null : _scanInsuree,
                    icon: const Icon(Icons.qr_code_scanner_rounded),
                    label: Text(context.tr('Scan QR')),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: AppButton(
                  variant: AppButtonVariant.primary,
                  expanded: true,
                  isLoading: _isLoading,
                  onPressed: _searchInsuree,
                  icon: const Icon(Icons.search_rounded),
                  label: Text(context.tr('Verify')),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildIdentityCard(BuildContext context, Insuree insuree) {
    final theme = Theme.of(context);
    final photo = insuree.photoBytes;
    final size = _photoZoomed ? 240.0 : 96.0;
    final image = GestureDetector(
      // APK: tapping the photo toggles a full-width view.
      onTap: () => setState(() => _photoZoomed = !_photoZoomed),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: SizedBox(
          width: size,
          height: size,
          child: photo == null
              ? ColoredBox(
                  color: theme.colorScheme.primaryContainer,
                  child: Icon(
                    Icons.person,
                    size: size * 0.6,
                    color: theme.colorScheme.onPrimaryContainer,
                  ),
                )
              : Image.memory(
                  photo,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => const Icon(Icons.person),
                ),
        ),
      ),
    );
    final details = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _labelled(context, 'Insurance Number', insuree.chfId),
        _labelled(context, 'Insuree Name', insuree.fullName),
        _labelled(context, 'Birth Date', insuree.dob ?? ''),
        _labelled(context, 'Gender', insuree.gender ?? ''),
        const SizedBox(height: 4),
        Text(
          context.tr(
            insuree.isCovered
                ? 'Policy Status: Covered'
                : 'Policy Status: Not Covered',
          ),
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.bold,
            color: insuree.isCovered
                ? CustomColors.SuccessGreen
                : CustomColors.NavRed,
          ),
        ),
      ],
    );
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: _photoZoomed
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(child: image),
                  const SizedBox(height: 12),
                  details,
                ],
              )
            : Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  image,
                  const SizedBox(width: 16),
                  Expanded(child: details),
                ],
              ),
      ),
    );
  }

  Widget _labelled(BuildContext context, String label, String value) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: '${context.tr(label)}: ',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            TextSpan(
              text: value,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One entry of the APK `policylist` layout.
class _PolicyCard extends StatelessWidget {
  const _PolicyCard({required this.policy, required this.hiddenFields});

  final InsureePolicy policy;
  final Set<String> hiddenFields;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (policy.expiryDate == null) {
      return Card(
        child: ListTile(
          leading: const Icon(Icons.policy_outlined),
          title: Text(context.tr('No policies registered.')),
        ),
      );
    }
    final lines = <String>[
      ..._deductionAndCeiling(context),
      ...enquiryBalanceLines(policy, hiddenFields, context.tr),
    ];
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    policy.code,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                Text(policy.expiryDate!, style: theme.textTheme.bodySmall),
                const SizedBox(width: 8),
                AppStatusBadge(
                  label: context.tr(policy.status),
                  tone: policy.isActive
                      ? AppStatusTone.success
                      : AppStatusTone.danger,
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(policy.name, style: theme.textTheme.bodyLarge),
            if (lines.isNotEmpty) const Divider(height: 20),
            for (final line in lines)
              Padding(
                padding: const EdgeInsets.only(bottom: 2),
                child: Text(line, style: theme.textTheme.bodyMedium),
              ),
          ],
        ),
      ),
    );
  }

  /// APK deduction/ceiling text driven by the product `deductible` value.
  List<String> _deductionAndCeiling(BuildContext context) {
    final type = policy.deductibleType ?? 0;
    final deduction = context.tr('Deduction');
    final ceiling = context.tr('Ceiling');
    if (type == 1 || type == 2 || type == 3) {
      return [
        if (policy.deductibleIp != null)
          '$deduction: ${formatEnquiryNumber(policy.deductibleIp)}',
        if (policy.ceilingIp != null)
          '$ceiling: ${formatEnquiryNumber(policy.ceilingIp)}',
      ];
    }
    if (type == 1.1 || type == 2.1 || type == 3.1) {
      String split(double? ip, double? op) => [
        if (ip != null) 'IP: ${formatEnquiryNumber(ip)}',
        if (op != null) 'OP: ${formatEnquiryNumber(op)}',
      ].join(' ');
      final deductions = split(policy.deductibleIp, policy.deductibleOp);
      final ceilings = split(policy.ceilingIp, policy.ceilingOp);
      return [
        if (deductions.isNotEmpty) '$deduction: $deductions',
        if (ceilings.isNotEmpty) '$ceiling: $ceilings',
      ];
    }
    return const [];
  }
}

/// Remaining-balance lines in APK order (`SubItem4`..`SubItem14`), keyed by
/// the master-data control names; a control with adjustability `N` hides
/// the line, and empty values are not shown.
List<String> enquiryBalanceLines(
  InsureePolicy policy,
  Set<String> hiddenFields,
  String Function(String) translate,
) {
  final entries = <(String, String, num?)>[
    (
      'TotalAdmissionsLeft',
      'Total admissions left',
      policy.totalAdmissionsLeft,
    ),
    ('TotalVisitsLeft', 'Total visits left', policy.totalVisitsLeft),
    (
      'TotalConsultationsLeft',
      'Total consultations left',
      policy.totalConsultationsLeft,
    ),
    ('TotalSurgeriesLeft', 'Total surgeries left', policy.totalSurgeriesLeft),
    (
      'TotalDelivieriesLeft',
      'Total deliveries left',
      policy.totalDeliveriesLeft,
    ),
    ('TotalAntenatalLeft', 'Total antenatal left', policy.totalAntenatalLeft),
    (
      'ConsultationAmountLeft',
      'Consultation amount left',
      policy.consultationAmountLeft,
    ),
    ('SurgeryAmountLeft', 'Surgery amount left', policy.surgeryAmountLeft),
    (
      'HospitalizationAmountLeft',
      'Hospitalization amount left',
      policy.hospitalizationAmountLeft,
    ),
    (
      'AntenatalAmountLeft',
      'Antenatal amount left',
      policy.antenatalAmountLeft,
    ),
    ('DeliveryAmountLeft', 'Delivery amount left', policy.deliveryAmountLeft),
  ];
  return [
    for (final (control, label, value) in entries)
      if (value != null && !hiddenFields.contains(control))
        '${translate(label)}: ${formatEnquiryNumber(value)}',
  ];
}

String formatEnquiryNumber(num? value) {
  if (value == null) return '';
  return value == value.truncate()
      ? value.truncate().toString()
      : value.toString();
}
