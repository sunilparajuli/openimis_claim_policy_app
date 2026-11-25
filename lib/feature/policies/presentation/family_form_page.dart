import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:openimis_claim_policy_app/core/localization/app_localizations.dart';
import 'package:openimis_claim_policy_app/feature/policies/models/policy_enrollment.dart';
import 'package:openimis_claim_policy_app/feature/policies/models/policy_insuree_rules.dart';
import 'package:openimis_claim_policy_app/feature/policies/models/policy_master_data.dart';
import 'package:openimis_claim_policy_app/feature/policies/presentation/widgets/policy_ui.dart';
import 'package:openimis_claim_policy_app/feature/policies/repositories/enrolment_officer_provider.dart';
import 'package:openimis_claim_policy_app/feature/shared/widgets/app_widgets.dart';

/// Region -> district -> ward -> village chosen on the APK `Family.html`.
class FamilyLocation {
  const FamilyLocation({
    required this.regionId,
    required this.districtId,
    required this.wardId,
    required this.villageId,
  });

  final int regionId;
  final int districtId;
  final int wardId;
  final int villageId;
}

/// APK `Family.html`: only the location cascade is visible; poverty,
/// confirmation, group type, ethnicity, address and SMS are hidden.
class FamilyFormPage extends ConsumerStatefulWidget {
  const FamilyFormPage({required this.application, this.initial, super.key});

  final PolicyApplication application;

  /// Family being edited (APK `Family.html?f=FamilyId`), null for a new one.
  final PolicyFamilyDraft? initial;

  @override
  ConsumerState<FamilyFormPage> createState() => _FamilyFormPageState();
}

class _FamilyFormPageState extends ConsumerState<FamilyFormPage> {
  int? _region;
  int? _district;
  int? _ward;
  int? _village;
  bool _initialized = false;

  void _initialize(PolicyMasterData data, PolicyOfficer? officer) {
    if (_initialized) return;
    _initialized = true;
    final initial = widget.initial;
    if (initial != null) {
      _village = initial.locationId;
      _ward = initial.wardId ?? data.location(_village)?.parentId;
      _district = initial.districtId ?? data.location(_ward)?.parentId;
      _region = initial.regionId ?? data.location(_district)?.parentId;
      return;
    }
    // APK: a list with a single row is selected automatically.
    final regions = data.regions(officer);
    if (regions.length == 1) _region = regions.single.id;
    _autoSelectBelow(data, officer);
  }

  void _autoSelectBelow(PolicyMasterData data, PolicyOfficer? officer) {
    if (_region != null && _district == null) {
      final districts = data.districts(_region, officer);
      if (districts.length == 1) _district = districts.single.id;
    }
    if (_district != null && _ward == null) {
      final wards = data.wards(_district);
      if (wards.length == 1) _ward = wards.single.id;
    }
    if (_ward != null && _village == null) {
      final villages = data.villages(_ward);
      if (villages.length == 1) _village = villages.single.id;
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(policyMasterDataProvider);
    final officer = ref.watch(enrolmentOfficerProvider);
    if (data == null) {
      return Scaffold(
        appBar: AppAppBar(title: Text(context.tr('Master data required'))),
        body: AppEmptyState(
          icon: Icons.cloud_off_outlined,
          message: context.tr('Master data required'),
          description: context.tr(
            'Synchronize master data before enrolling a beneficiary.',
          ),
        ),
      );
    }
    _initialize(data, officer);
    final title = widget.initial != null
        ? context.tr('Family')
        : widget.application == PolicyApplication.hiv
        ? context.tr('New HIV beneficiary')
        : context.tr('New CSU household');
    return PolicyFormScaffold(
      title: title,
      actionLabel: context.tr(widget.initial == null ? 'Next' : 'Save'),
      actionIcon: widget.initial == null
          ? Icons.arrow_forward_rounded
          : Icons.save_outlined,
      onAction: _submit,
      children: [
        _dropdown(
          label: 'Region',
          value: _region,
          options: data.regions(officer),
          onChanged: (value) => setState(() {
            _region = value;
            _district = _ward = _village = null;
            _autoSelectBelow(data, officer);
          }),
        ),
        _dropdown(
          label: 'District',
          value: _district,
          parent: _region,
          options: data.districts(_region, officer),
          onChanged: (value) => setState(() {
            _district = value;
            _ward = _village = null;
            _autoSelectBelow(data, officer);
          }),
        ),
        _dropdown(
          label: 'Ward',
          value: _ward,
          parent: _district,
          options: data.wards(_district),
          onChanged: (value) => setState(() {
            _ward = value;
            _village = null;
            _autoSelectBelow(data, officer);
          }),
        ),
        _dropdown(
          label: 'Village',
          value: _village,
          parent: _ward,
          options: data.villages(_ward),
          onChanged: (value) => setState(() => _village = value),
        ),
      ],
    );
  }

  Widget _dropdown({
    required String label,
    required int? value,
    required List<PolicyLocation> options,
    required ValueChanged<int?> onChanged,
    int? parent,
  }) => AppDropdownField<int>(
    key: ValueKey('$label-$parent-$value-${options.length}'),
    value: options.any((option) => option.id == value) ? value : null,
    labelText: '${context.tr(label)} *',
    items: [
      for (final option in options)
        DropdownMenuItem(value: option.id, child: Text(option.name)),
    ],
    onChanged: onChanged,
  );

  void _submit() {
    final region = _region;
    final district = _district;
    final ward = _ward;
    final village = _village;
    if (region == null || district == null || ward == null || village == null) {
      showPolicyMessage(context, PolicyInsureeRules.fieldRequired);
      return;
    }
    Navigator.pop(
      context,
      FamilyLocation(
        regionId: region,
        districtId: district,
        wardId: ward,
        villageId: village,
      ),
    );
  }
}
