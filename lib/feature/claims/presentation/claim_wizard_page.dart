import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:openimis_claim_policy_app/core/config/currency_provider.dart';
import 'package:openimis_claim_policy_app/core/localization/app_localizations.dart';
import 'package:openimis_claim_policy_app/core/monitoring/error_reporting.dart';
import 'package:openimis_claim_policy_app/core/utils/insuree_number.dart';
import 'package:openimis_claim_policy_app/feature/claims/models/claim_form_rules.dart';
import 'package:openimis_claim_policy_app/feature/claims/models/claim_program.dart';
import 'package:openimis_claim_policy_app/feature/claims/models/claim_service_item_model.dart';
import 'package:openimis_claim_policy_app/feature/claims/models/claim_submission_model.dart';
import 'package:openimis_claim_policy_app/feature/claims/models/diagnosis_model.dart';
import 'package:openimis_claim_policy_app/feature/claims/models/remote_claim.dart';
import 'package:openimis_claim_policy_app/feature/claims/presentation/claim_line_sheets.dart';
import 'package:openimis_claim_policy_app/feature/claims/repositories/claim_repository.dart';
import 'package:openimis_claim_policy_app/feature/claims/repositories/claim_setup_repository.dart';
import 'package:openimis_claim_policy_app/feature/claims/repositories/offline_claim_repository.dart';
import 'package:openimis_claim_policy_app/feature/insuree/models/insuree_model.dart';
import 'package:openimis_claim_policy_app/feature/insuree/presentation/insuree_qr_scanner_page.dart';
import 'package:openimis_claim_policy_app/feature/shared/providers/user_session_provider.dart';
import 'package:openimis_claim_policy_app/feature/shared/utils/styles/app_color.dart';
import 'package:openimis_claim_policy_app/feature/shared/widgets/app_widgets.dart';

/// Claim form of the Claims CSU APK (`ClaimActivity`).
///
/// * New claim: "Post claim" validates like the APK and **saves locally**;
///   upload happens later from the pending-claims sheet (Synchronize).
/// * [claimUuid] (from the listing): an Entered claim is editable and can be
///   deleted; with [readOnly] (Accepted / Rejected) it can only be archived.
/// * [restoreFrom] (Retrieve -> Restore): a new claim prefilled from a
///   claim downloaded with `GetClaims`.
class ClaimWizardPage extends ConsumerStatefulWidget {
  const ClaimWizardPage({
    super.key,
    this.prefilledInsuree,
    this.claimUuid,
    this.readOnly = false,
    this.restoreFrom,
  });

  final Insuree? prefilledInsuree;
  final String? claimUuid;
  final bool readOnly;
  final RemoteClaim? restoreFrom;

  @override
  ConsumerState<ClaimWizardPage> createState() => _ClaimWizardPageState();
}

class _ClaimWizardPageState extends ConsumerState<ClaimWizardPage> {
  int _currentStep = 0;

  final _chfIdController = TextEditingController();
  final _claimCodeController = TextEditingController();
  final _prefixController = TextEditingController();
  final _testNumberController = TextEditingController();
  final _healthFacilityController = TextEditingController();
  final _claimAdminController = TextEditingController();

  DateTime? _startDate;
  DateTime? _endDate;
  ClaimVisitType? _visitType;
  ClaimProgram? _selectedProgram;
  bool? _tdr;
  Diagnosis? _primaryDiagnosis;

  /// Year and programme parts of the locked prefix (`prefixYear`,
  /// `prefixProgramCode` in the APK).
  String _prefixYear = '';
  String _prefixProgramCode = '';

  final List<ClaimedService> _selectedServices = [];
  final List<ClaimedItem> _selectedItems = [];

  bool _isSubmitting = false;
  bool _isLoading = false;

  MoneyFormatter get _money => ref.read(moneyFormatterProvider);
  ClaimRepository get _repository => ref.read(claimRepositoryProvider);

  bool get _isEditing => widget.claimUuid != null;
  bool get _locked => widget.readOnly;
  bool get _isCheque => _selectedProgram?.isChequeSante == true;

  @override
  void initState() {
    super.initState();
    ErrorReporting.setWorkflow(AppWorkflow.claims);
    final session = ref.read(userSessionProvider).value;
    final administrator = ref
        .read(claimMasterDataStoreProvider)
        .value
        ?.administrator;
    _healthFacilityController.text =
        session?.healthFacilityCode ?? administrator?.healthFacilityCode ?? '';
    _claimAdminController.text =
        session?.claimAdminCode ?? administrator?.code ?? '';
    _chfIdController.text = widget.prefilledInsuree?.chfId ?? '';
    _updatePrefix();

    final restore = widget.restoreFrom;
    if (restore != null) _fillFromRestore(restore);
    if (widget.claimUuid != null) _loadStoredClaim(widget.claimUuid!);
  }

  @override
  void dispose() {
    _chfIdController.dispose();
    _claimCodeController.dispose();
    _prefixController.dispose();
    _testNumberController.dispose();
    _healthFacilityController.dispose();
    _claimAdminController.dispose();
    super.dispose();
  }

  // ---------------------------------------------------------------------------
  // Prefix / programme / dates (APK ClaimActivity listeners)
  // ---------------------------------------------------------------------------

  void _updatePrefix() {
    if (_isCheque) return;
    _prefixController.text = ClaimFormRules.claimPrefix(
      healthFacilityCode: _healthFacilityController.text,
      year: _prefixYear,
      programCode: _prefixProgramCode,
    );
  }

  void _selectProgram(ClaimProgram program, {bool clearLines = true}) {
    _selectedProgram = program;
    if (clearLines) {
      _claimCodeController.clear();
      _selectedServices.clear();
      _selectedItems.clear();
    }
    if (!program.isPal) {
      _testNumberController.clear();
      _tdr = null;
    }
    if (program.isChequeSante) {
      _prefixController.clear();
    } else {
      _prefixProgramCode = program.code;
      _updatePrefix();
    }
  }

  void _selectStartDate(DateTime date) {
    _startDate = date;
    if (_endDate == null) {
      _endDate = date;
      if (!_isCheque) {
        _prefixYear = '${date.year}';
        _updatePrefix();
      }
    }
  }

  void _selectEndDate(DateTime date) {
    _endDate = date;
    if (!_isCheque) {
      _prefixYear = '${date.year}';
      _updatePrefix();
    }
  }

  // ---------------------------------------------------------------------------
  // Loading existing claims
  // ---------------------------------------------------------------------------

  Future<void> _loadStoredClaim(String claimUuid) async {
    setState(() => _isLoading = true);
    final record = await ref
        .read(offlineClaimRepositoryProvider)
        .getClaim(claimUuid);
    if (!mounted) return;
    final claim = record?.submission;
    if (claim == null) {
      setState(() => _isLoading = false);
      await showAppFeedbackDialog(
        context: context,
        type: AppFeedbackType.error,
        message: context.tr('Claim data not found'),
      );
      if (mounted) Navigator.pop(context);
      return;
    }
    setState(() {
      _healthFacilityController.text = claim.healthFacility;
      _claimAdminController.text = claim.claimAdmin;
      _chfIdController.text = claim.insureeChfId;
      _startDate = claim.startDate;
      _endDate = claim.endDate;
      _primaryDiagnosis = claim.primaryDiagnosis;
      _selectedProgram = claim.program;
      _prefixProgramCode = claim.program?.code ?? '';
      _prefixController.text = claim.claimPrefix;
      _claimCodeController.text = claim.claimCodeSuffix;
      _testNumberController.text = claim.testNumber ?? '';
      _tdr = claim.tdr;
      _visitType = claim.visitType;
      _selectedServices
        ..clear()
        ..addAll(claim.services);
      _selectedItems
        ..clear()
        ..addAll(claim.items);
      _isLoading = false;
    });
  }

  /// APK `fillClaimFromRestore`.
  void _fillFromRestore(RemoteClaim claim) {
    final repository = _repository;
    _claimCodeController.text = '${RemoteClaim.restoredPrefix}${claim.code}';
    _chfIdController.text = claim.status == RemoteClaimStatus.rejected
        ? claim.insureeChfId
        : '';
    _startDate = claim.dateFrom;
    _endDate = claim.dateTo;
    _primaryDiagnosis = repository.diagnosisByName(claim.mainDiagnosis);
    final program = repository.programByName(claim.programName);
    if (program != null) _selectProgram(program, clearLines: false);
    _visitType = ClaimVisitType.fromCode(claim.visitType);
    for (final line in claim.items) {
      final known = repository.itemByCode(line.code);
      _selectedItems.add(
        ClaimedItem(
          item:
              known ??
              MedicationItem(
                code: line.code,
                name: line.name,
                price: line.price,
              ),
          quantity: double.tryParse(line.quantityProvided)?.toInt() ?? 1,
          price: line.price,
        ),
      );
    }
    for (final line in claim.services) {
      final known = repository.serviceByCode(line.code);
      _selectedServices.add(
        ClaimedService(
          service:
              known ??
              MedicalService(
                code: line.code,
                name: line.name,
                price: line.price,
                packageType: line.packageType ?? ServicePackageType.simple,
              ),
          quantity: double.tryParse(line.quantityProvided)?.toInt() ?? 1,
          price: line.price,
        ),
      );
    }
  }

  // ---------------------------------------------------------------------------
  // Post / delete / archive
  // ---------------------------------------------------------------------------

  String get _normalizedChfId => InsureeNumber.normalize(_chfIdController.text);

  String? _validate() {
    final repository = _repository;
    return ClaimFormRules.validate(
      healthFacilityCode: _healthFacilityController.text.trim(),
      claimAdminCode: _claimAdminController.text.trim(),
      claimAdminMandatory:
          repository.adjustability('ClaimAdministrator') == 'M',
      claimCodeSuffix: _claimCodeController.text,
      insureeNumber: _normalizedChfId,
      startDate: _startDate,
      endDate: _endDate,
      diagnosis: _primaryDiagnosis,
      program: _selectedProgram,
      isKnownProgram: repository.containsProgram,
      isKnownDiagnosis: repository.containsDiagnosis,
      claimPrefix: _prefixController.text,
      visitType: _visitType,
      serviceCount: _selectedServices.length,
      itemCount: _selectedItems.length,
      testNumber: _testNumberController.text,
      tdr: _tdr,
    );
  }

  Future<void> _postClaim() async {
    final message = _validate();
    if (message != null) {
      await showAppFeedbackDialog(
        context: context,
        type: AppFeedbackType.warning,
        message: context.tr(message),
      );
      return;
    }
    setState(() => _isSubmitting = true);
    final administrator = ref
        .read(claimMasterDataStoreProvider)
        .value
        ?.administrator;
    final program = _selectedProgram!;
    final submission = ClaimSubmission(
      claimCode: _prefixController.text + _claimCodeController.text,
      claimPrefix: _prefixController.text,
      healthFacility: _healthFacilityController.text.trim(),
      healthFacilityId: administrator?.healthFacilityId,
      claimAdmin: _claimAdminController.text.trim(),
      claimAdminId: administrator?.id,
      insureeChfId: _normalizedChfId,
      startDate: _startDate!,
      endDate: _endDate!,
      claimDate: DateTime.now(),
      visitType: _visitType!,
      program: program,
      testNumber: program.isPal ? _testNumberController.text : null,
      tdr: program.isPal ? _tdr : null,
      primaryDiagnosis: _primaryDiagnosis!,
      services: List.of(_selectedServices),
      items: List.of(_selectedItems),
    );
    try {
      await ref
          .read(pendingClaimsCountProvider.notifier)
          .saveOffline(submission, claimUuid: widget.claimUuid);
    } catch (error) {
      if (!mounted) return;
      setState(() => _isSubmitting = false);
      await showAppFeedbackDialog(
        context: context,
        type: AppFeedbackType.error,
        message: context.tr('Error occurred while processing data'),
      );
      return;
    }
    if (!mounted) return;
    setState(() {
      _isSubmitting = false;
      if (!_isEditing) _clearForm();
    });
    await showAppFeedbackDialog(
      context: context,
      type: AppFeedbackType.success,
      message: context.tr(
        'Claim saved on this device. To send it to the server, open Synchronize and select Upload claims.',
      ),
    );
    if (!mounted) return;
    if (_isEditing || widget.restoreFrom != null) Navigator.pop(context, true);
  }

  /// APK `ClearForm` (keeps facility and administrator).
  void _clearForm() {
    _claimCodeController.clear();
    _chfIdController.clear();
    _startDate = null;
    _endDate = null;
    _primaryDiagnosis = null;
    _selectedProgram = null;
    _selectedServices.clear();
    _selectedItems.clear();
    _visitType = null;
    _testNumberController.clear();
    _tdr = null;
    _prefixController.clear();
    _currentStep = 0;
  }

  Future<void> _confirmNew() async {
    if (_selectedServices.isEmpty && _selectedItems.isEmpty) {
      setState(_clearForm);
      return;
    }
    final confirmed = await showAppConfirmationSheet(
      context: context,
      title: context.tr('New Claim'),
      message: context.tr(
        'There is an unsaved claim. Do you want to discard and start new claim?',
      ),
      confirmLabel: context.tr('Yes'),
      cancelLabel: context.tr('No'),
    );
    if (confirmed == true && mounted) setState(_clearForm);
  }

  Future<void> _confirmDelete() async {
    final uuid = widget.claimUuid;
    if (uuid == null) return;
    final confirmed = await showAppConfirmationSheet(
      context: context,
      title: context.tr('Delete Claim'),
      message: context.tr('Do you want to delete this claim?'),
      confirmLabel: context.tr('Delete Claim'),
      cancelLabel: context.tr('No'),
      destructive: true,
      icon: Icons.delete_outline,
    );
    if (confirmed != true || !mounted) return;
    await ref.read(pendingClaimsCountProvider.notifier).deleteClaim(uuid);
    if (mounted) Navigator.pop(context, true);
  }

  Future<void> _confirmArchive() async {
    final uuid = widget.claimUuid;
    if (uuid == null) return;
    final confirmed = await showAppConfirmationSheet(
      context: context,
      title: context.tr('Archive Claim'),
      message: context.tr('Do you want to archive this claim?'),
      confirmLabel: context.tr('Archive Claim'),
      cancelLabel: context.tr('No'),
      icon: Icons.archive_outlined,
    );
    if (confirmed != true || !mounted) return;
    await ref.read(pendingClaimsCountProvider.notifier).archiveClaim(uuid);
    if (mounted) Navigator.pop(context, true);
  }

  Future<void> _scanInsuree() async {
    final mpi = await Navigator.push<String>(
      context,
      MaterialPageRoute(builder: (_) => const InsureeQrScannerPage()),
    );
    if (!mounted || mpi == null) return;
    setState(() => _chfIdController.text = mpi);
  }

  // ---------------------------------------------------------------------------
  // Build
  // ---------------------------------------------------------------------------

  double get _servicesTotal =>
      _selectedServices.fold(0.0, (sum, s) => sum + s.total);
  double get _itemsTotal => _selectedItems.fold(0.0, (sum, i) => sum + i.total);
  double get _grandTotal => _servicesTotal + _itemsTotal;

  @override
  Widget build(BuildContext context) {
    ref.watch(moneyFormatterProvider);
    final title = _locked || _isEditing
        ? context.tr('Claim')
        : context.tr('New Claim Form');
    return Scaffold(
      appBar: AppAppBar(
        title: Text(title),
        actions: [
          if (!_isEditing && !_locked)
            IconButton(
              tooltip: context.tr('New'),
              icon: const Icon(Icons.note_add_outlined),
              onPressed: _isSubmitting ? null : _confirmNew,
            ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(24),
          child: Container(
            color: CustomColors.BrandPurple.withValues(alpha: 0.1),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '${context.tr('Services')}: ${_selectedServices.length}  '
                    '${context.tr('Items')}: ${_selectedItems.length}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 12,
                    ),
                  ),
                ),
                Flexible(
                  child: Text(
                    _money.format(_grandTotal),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.end,
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 12,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      body: _isLoading
          ? const AppLoadingIndicator()
          : Stepper(
              currentStep: _currentStep,
              onStepTapped: (step) {
                if (!_isSubmitting) setState(() => _currentStep = step);
              },
              onStepContinue: () {
                if (_currentStep < 4) setState(() => _currentStep += 1);
              },
              onStepCancel: () {
                if (_currentStep > 0) setState(() => _currentStep -= 1);
              },
              controlsBuilder: _controls,
              // Default is 60 left / 24 right; keep just enough room for the
              // step line, and 8 on top so floating labels are not clipped.
              contentPadding: const EdgeInsetsDirectional.only(
                start: 44,
                end: 12,
                top: 8,
                bottom: 12,
              ),
              steps: [
                Step(
                  title: Text(context.tr('Claim Details')),
                  isActive: _currentStep >= 0,
                  content: _buildDetails(),
                ),
                Step(
                  title: Text(context.tr('Diagnosis')),
                  isActive: _currentStep >= 1,
                  content: _buildDiagnosis(),
                ),
                Step(
                  title: Text(
                    '${context.tr('Services')} (${_selectedServices.length})',
                  ),
                  isActive: _currentStep >= 2,
                  content: _buildServices(),
                ),
                Step(
                  title: Text(
                    '${context.tr('Items')} (${_selectedItems.length})',
                  ),
                  isActive: _currentStep >= 3,
                  content: _buildItems(),
                ),
                Step(
                  title: Text(context.tr('Review')),
                  isActive: _currentStep >= 4,
                  content: _buildReview(),
                ),
              ],
            ),
    );
  }

  Widget _controls(BuildContext context, ControlsDetails details) {
    final isLastStep = _currentStep == 4;
    if (!isLastStep) {
      return Padding(
        padding: const EdgeInsets.only(top: 16),
        // Back and Continue share the row equally.
        child: Row(
          children: [
            if (_currentStep > 0) ...[
              Expanded(
                child: AppButton(
                  variant: AppButtonVariant.secondary,
                  expanded: true,
                  onPressed: _isSubmitting ? null : details.onStepCancel,
                  icon: const Icon(Icons.arrow_back_rounded),
                  label: Text(context.tr('Back')),
                ),
              ),
              const SizedBox(width: 12),
            ],
            Expanded(
              child: AppButton(
                variant: AppButtonVariant.primary,
                expanded: true,
                onPressed: _isSubmitting ? null : details.onStepContinue,
                icon: const Icon(Icons.arrow_forward_rounded),
                label: Text(context.tr('Continue')),
              ),
            ),
          ],
        ),
      );
    }
    final Widget secondary;
    if (_locked) {
      secondary = AppButton(
        variant: AppButtonVariant.secondary,
        onPressed: _confirmArchive,
        icon: const Icon(Icons.archive_outlined),
        label: Text(context.tr('Archive Claim')),
      );
    } else if (_isEditing) {
      secondary = AppButton(
        variant: AppButtonVariant.secondary,
        onPressed: _isSubmitting ? null : _confirmDelete,
        icon: const Icon(Icons.delete_outline),
        label: Text(context.tr('Delete Claim')),
      );
    } else {
      secondary = AppButton(
        variant: AppButtonVariant.secondary,
        onPressed: _isSubmitting ? null : details.onStepCancel,
        icon: const Icon(Icons.arrow_back_rounded),
        label: Text(context.tr('Back')),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!_locked)
            AppButton(
              variant: AppButtonVariant.primary,
              onPressed: _isSubmitting ? null : _postClaim,
              isLoading: _isSubmitting,
              icon: const Icon(Icons.save_outlined),
              label: Text(context.tr('Save claim on device')),
            ),
          const SizedBox(height: 8),
          secondary,
        ],
      ),
    );
  }

  Widget _buildDetails() {
    final programs = _repository.getEligiblePrograms();
    final programValue = programs
        .where((program) => program == _selectedProgram)
        .firstOrNull;
    final now = DateTime.now();
    Widget pair(Widget first, Widget second) => Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: first),
        const SizedBox(width: 8),
        Expanded(child: second),
      ],
    );
    final showClaimAdmin =
        _repository.adjustability('ClaimAdministrator') != 'N';
    final facility = AppTextField(
      controller: _healthFacilityController,
      readOnly: true,
      maxLength: ClaimFormRules.facilityCodeMaxLength,
      decoration: InputDecoration(
        labelText: context.tr('Health Facility Code'),
        prefixIcon: const Icon(Icons.local_hospital),
        counterText: '',
      ),
    );
    final startDate = AppDateField(
      labelText: context.tr('Start Date'),
      value: _startDate,
      enabled: !_locked,
      firstDate: DateTime(2000),
      lastDate: DateTime(now.year + 1, 12, 31),
      onChanged: (date) => setState(() => _selectStartDate(date)),
    );
    final endDate = AppDateField(
      labelText: context.tr('End Date'),
      value: _endDate,
      enabled: !_locked,
      firstDate: DateTime(2000),
      lastDate: DateTime(now.year + 1, 12, 31),
      onChanged: (date) => setState(() => _selectEndDate(date)),
    );
    return Column(
      children: [
        // Facility and Claim Admin side by side.
        if (showClaimAdmin)
          pair(
            facility,
            AppTextField(
              controller: _claimAdminController,
              readOnly: true,
              maxLength: ClaimFormRules.facilityCodeMaxLength,
              decoration: InputDecoration(
                labelText: context.tr('Claim Admin'),
                prefixIcon: const Icon(Icons.person),
                counterText: '',
              ),
            ),
          )
        else
          facility,
        const SizedBox(height: 12),
        AppTextField(
          controller: _chfIdController,
          readOnly: _locked,
          maxLength: ClaimFormRules.insureeNumberMaxLength,
          decoration: InputDecoration(
            labelText: context.tr('Insurance No'),
            prefixIcon: const Icon(Icons.badge),
            counterText: '',
            suffixIcon: _locked
                ? null
                : IconButton(
                    tooltip: context.tr('Scan QR Code'),
                    icon: const Icon(Icons.qr_code_scanner),
                    onPressed: _scanInsuree,
                  ),
          ),
        ),
        const SizedBox(height: 12),
        pair(startDate, endDate),
        const SizedBox(height: 12),
        AppDropdownField<ClaimProgram>(
          value: programValue,
          enabled: !_locked && !_isEditing,
          decoration: InputDecoration(
            labelText: context.tr('Program'),
            prefixIcon: const Icon(Icons.account_balance_outlined),
          ),
          hint: programValue == null && _selectedProgram != null
              ? Text(_selectedProgram!.name)
              : null,
          items: programs
              .map(
                (program) =>
                    DropdownMenuItem(value: program, child: Text(program.name)),
              )
              .toList(growable: false),
          onChanged: (program) {
            if (program == null) return;
            setState(() => _selectProgram(program));
          },
        ),
        const SizedBox(height: 12),
        if (_isCheque)
          // Chèque Santé: the cheque number is typed, then the claim code.
          pair(
            AppTextField(
              controller: _prefixController,
              readOnly: _locked,
              decoration: InputDecoration(
                labelText: context.tr('Cheque Number'),
                prefixIcon: const Icon(Icons.receipt_long_outlined),
              ),
            ),
            _claimCodeField(),
          )
        else
          // The prefix is fixed (facility.year.programme.), so it is shown in
          // front of the claim code and the code gets the full width.
          _claimCodeField(lockedPrefix: _prefixController.text),
        if (_selectedProgram?.isPal == true) ...[
          const SizedBox(height: 12),
          AppTextField(
            controller: _testNumberController,
            readOnly: _locked,
            decoration: InputDecoration(
              labelText: context.tr('Test Number'),
              prefixIcon: const Icon(Icons.science_outlined),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Text(context.tr('TDR')),
              const SizedBox(width: 12),
              ChoiceChip(
                label: Text(context.tr('Positive')),
                selected: _tdr == true,
                onSelected: _locked ? null : (_) => setState(() => _tdr = true),
              ),
              const SizedBox(width: 8),
              ChoiceChip(
                label: Text(context.tr('Negative')),
                selected: _tdr == false,
                onSelected: _locked
                    ? null
                    : (_) => setState(() => _tdr = false),
              ),
            ],
          ),
        ],
        const SizedBox(height: 12),
        AppDropdownField<ClaimVisitType>(
          value: _visitType,
          enabled: !_locked,
          decoration: InputDecoration(
            labelText: context.tr('Visit Type'),
            prefixIcon: const Icon(Icons.emergency),
          ),
          items: ClaimVisitType.values
              .map(
                (type) => DropdownMenuItem(
                  value: type,
                  child: Text(context.tr(type.label)),
                ),
              )
              .toList(growable: false),
          onChanged: (type) => setState(() => _visitType = type),
        ),
      ],
    );
  }

  Widget _claimCodeField({String? lockedPrefix}) {
    final hasPrefix = lockedPrefix != null && lockedPrefix.isNotEmpty;
    return AppTextField(
      controller: _claimCodeController,
      readOnly: _locked,
      maxLength: ClaimFormRules.claimCodeInputMaxLength,
      decoration: InputDecoration(
        labelText: context.tr('Claim Code'),
        counterText: '',
        prefixIcon: lockedPrefix == null
            ? null
            : const Icon(Icons.lock_outline),
        prefixText: hasPrefix ? lockedPrefix : null,
        floatingLabelBehavior: hasPrefix ? FloatingLabelBehavior.always : null,
        helperText: lockedPrefix == null
            ? null
            : context.tr(
                hasPrefix
                    ? 'Prefix is locked: facility code, year and program.'
                    : 'Select a program to set the prefix.',
              ),
        helperMaxLines: 2,
      ),
    );
  }

  Widget _buildDiagnosis() {
    return AppAutocompleteField<Diagnosis>(
      key: ValueKey(_primaryDiagnosis?.code),
      options: _repository.getDiagnoses(),
      initialValue: _primaryDiagnosis,
      enabled: !_locked,
      labelText: context.tr('Diagnosis'),
      hintText: context.tr('Type an ICD code or diagnosis name'),
      prefixIcon: const Icon(Icons.search),
      displayStringForOption: (diagnosis) =>
          '${diagnosis.code}: ${diagnosis.name}',
      searchStringForOption: (diagnosis) =>
          '${diagnosis.code} ${diagnosis.name}',
      onSelected: (diagnosis) => setState(() => _primaryDiagnosis = diagnosis),
      onCleared: () => setState(() => _primaryDiagnosis = null),
    );
  }

  Widget _buildServices() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppMoneySummaryRow(
          label: context.tr('Services'),
          value: _money.format(_servicesTotal),
          emphasized: true,
        ),
        const SizedBox(height: 8),
        if (_selectedServices.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Text(
              context.tr('No services added yet. Tap below to add a service.'),
              style: const TextStyle(color: Colors.grey),
            ),
          ),
        for (final service in _selectedServices)
          Card(
            margin: const EdgeInsets.symmetric(vertical: 4),
            child: ListTile(
              title: Text('${service.service.code} — ${service.service.name}'),
              subtitle: Text(
                [
                  '${service.quantity} × ${_money.format(service.price)}',
                  for (final sub in service.packageEntries)
                    if (sub.quantity > 0)
                      '  ${sub.code}: ${sub.quantity} × ${sub.price}',
                ].join('\n'),
              ),
              trailing: _locked
                  ? Text(_money.format(service.total))
                  : IconButton(
                      icon: const Icon(
                        Icons.delete_outline,
                        color: CustomColors.NavRed,
                      ),
                      onPressed: () =>
                          setState(() => _selectedServices.remove(service)),
                    ),
            ),
          ),
        if (!_locked) ...[
          const SizedBox(height: 8),
          AppButton(
            variant: AppButtonVariant.primary,
            onPressed: _addService,
            icon: const Icon(Icons.add_circle_outline),
            label: Text(context.tr('Add Services')),
          ),
        ],
      ],
    );
  }

  Widget _buildItems() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppMoneySummaryRow(
          label: context.tr('Items'),
          value: _money.format(_itemsTotal),
          emphasized: true,
        ),
        const SizedBox(height: 8),
        if (_selectedItems.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Text(
              context.tr('No medications/items added yet.'),
              style: const TextStyle(color: Colors.grey),
            ),
          ),
        for (final item in _selectedItems)
          Card(
            margin: const EdgeInsets.symmetric(vertical: 4),
            child: ListTile(
              title: Text('${item.item.code} — ${item.item.name}'),
              subtitle: Text('${item.quantity} × ${_money.format(item.price)}'),
              trailing: _locked
                  ? Text(_money.format(item.total))
                  : IconButton(
                      icon: const Icon(
                        Icons.delete_outline,
                        color: CustomColors.NavRed,
                      ),
                      onPressed: () =>
                          setState(() => _selectedItems.remove(item)),
                    ),
            ),
          ),
        if (!_locked) ...[
          const SizedBox(height: 8),
          AppButton(
            variant: AppButtonVariant.primary,
            onPressed: _addItem,
            icon: const Icon(Icons.add_circle_outline),
            label: Text(context.tr('Add Items')),
          ),
        ],
      ],
    );
  }

  Widget _buildReview() {
    String date(DateTime? value) =>
        value == null ? '' : value.toIso8601String().substring(0, 10);
    final rows = <(String, String)>[
      ('Claim Code', _prefixController.text + _claimCodeController.text),
      ('Insurance No', _chfIdController.text),
      ('Health Facility Code', _healthFacilityController.text),
      ('Program', _selectedProgram?.name ?? ''),
      ('Start Date', date(_startDate)),
      ('End Date', date(_endDate)),
      (
        'Diagnosis',
        _primaryDiagnosis == null
            ? ''
            : '${_primaryDiagnosis!.code} - ${_primaryDiagnosis!.name}',
      ),
      ('Visit Type', _visitType == null ? '' : context.tr(_visitType!.label)),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppMoneySummaryRow(
          label: context.tr('Total Claim Amount'),
          value: _money.format(_grandTotal),
          emphasized: true,
        ),
        const SizedBox(height: 12),
        // Two columns on phones, three on wider screens.
        LayoutBuilder(
          builder: (context, constraints) {
            const spacing = 12.0;
            final columns = constraints.maxWidth >= 600 ? 3 : 2;
            final width =
                (constraints.maxWidth - spacing * (columns - 1)) / columns;
            return Wrap(
              spacing: spacing,
              runSpacing: spacing,
              children: [
                for (final (label, value) in rows)
                  SizedBox(
                    width: width,
                    child: _ReviewField(label: context.tr(label), value: value),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }

  List<MedicalService> _programServices() {
    final program = _selectedProgram;
    return program == null ? const [] : _repository.servicesForProgram(program);
  }

  List<MedicationItem> _programItems() {
    final program = _selectedProgram;
    return program == null ? const [] : _repository.itemsForProgram(program);
  }

  Future<void> _addService() async {
    final service = await showAddServiceSheet(
      context: context,
      services: _programServices(),
      formatMoney: _money.format,
    );
    if (service != null && mounted) {
      setState(() => _selectedServices.add(service));
    }
  }

  Future<void> _addItem() async {
    final item = await showAddItemSheet(
      context: context,
      items: _programItems(),
      formatMoney: _money.format,
    );
    if (item != null && mounted) setState(() => _selectedItems.add(item));
  }
}

/// One label/value cell of the Review grid.
class _ReviewField extends StatelessWidget {
  const _ReviewField({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: theme.textTheme.labelSmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          value.isEmpty ? '—' : value,
          style: theme.textTheme.bodyMedium?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }
}
