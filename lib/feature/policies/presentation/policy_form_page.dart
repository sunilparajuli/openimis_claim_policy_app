import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:openimis_claim_policy_app/core/localization/app_localizations.dart';
import 'package:openimis_claim_policy_app/feature/policies/models/offline_policy_enrollment.dart';
import 'package:openimis_claim_policy_app/feature/policies/models/policy_cheque.dart';
import 'package:openimis_claim_policy_app/feature/policies/models/policy_enrollment.dart';
import 'package:openimis_claim_policy_app/feature/policies/models/policy_insuree_rules.dart';
import 'package:openimis_claim_policy_app/feature/policies/models/policy_master_data.dart';
import 'package:openimis_claim_policy_app/feature/policies/models/policy_product.dart';
import 'package:openimis_claim_policy_app/feature/policies/presentation/widgets/policy_ui.dart';
import 'package:openimis_claim_policy_app/feature/policies/repositories/enrolment_officer_provider.dart';
import 'package:openimis_claim_policy_app/feature/shared/widgets/app_widgets.dart';

/// APK `Policy.html`: enrolment date filters the products (officer region and
/// district, CSU/VIH programme rule); start and expiry dates come from
/// `getPolicyPeriod` (start locked when the product uses cycles); the value
/// comes from `getPolicyValue`; the officer is the logged officer. CSU
/// Chèque Santé products add the cheque number and pregnancy age.
class PolicyFormPage extends ConsumerStatefulWidget {
  const PolicyFormPage({required this.enrollment, this.policyIndex, super.key});

  final OfflinePolicyEnrollment enrollment;
  final int? policyIndex;

  @override
  ConsumerState<PolicyFormPage> createState() => _PolicyFormPageState();
}

class _PolicyFormPageState extends ConsumerState<PolicyFormPage> {
  final _policyNumber = TextEditingController();
  DateTime? _enrolDate;
  int? _productId;
  DateTime? _startDate;
  DateTime? _expiryDate;
  bool _hasCycle = false;
  num _value = 0;
  int? _pregnancyAge;
  PolicyDraft? _existing;

  PolicyApplication get _application => widget.enrollment.application;

  @override
  void initState() {
    super.initState();
    final index = widget.policyIndex;
    if (index != null) {
      final policy = widget.enrollment.policies[index];
      _existing = policy;
      _enrolDate = policy.enrolmentDate;
      _productId = policy.productId;
      _startDate = policy.startDate;
      _expiryDate = policy.expiryDate;
      _hasCycle = policy.hasCycle;
      _value = policy.value;
      _pregnancyAge = policy.pregnancyAge;
      _policyNumber.text = policy.policyNumber ?? '';
    }
  }

  @override
  void dispose() {
    _policyNumber.dispose();
    super.dispose();
  }

  /// APK JS `getPolicyPeriod(date, ProdId, ...)` followed by
  /// `getPolicyValue(date, ..., HasCycle, 0, "N")`.
  void _recalculate(PolicyProduct? product, DateTime? date) {
    if (product == null || date == null) return;
    final period = PolicyMath.period(product, date);
    _startDate = period.startDate;
    _expiryDate = period.expiryDate;
    _hasCycle = period.hasCycle;
    _value = PolicyMath.newPolicyValue(
      product: product,
      members: widget.enrollment.insurees,
      enrolDate: date,
      hasCycle: period.hasCycle,
    );
  }

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(policyMasterDataProvider);
    final officer = ref.watch(enrolmentOfficerProvider);
    if (data == null || officer == null) {
      return Scaffold(
        appBar: AppAppBar(title: Text(context.tr('Policy'))),
        body: AppEmptyState(
          icon: Icons.cloud_off_outlined,
          message: context.tr('Master data required'),
          description: context.tr(
            'Synchronize master data before enrolling a beneficiary.',
          ),
        ),
      );
    }
    final location = data.officerRegionDistrict(officer);
    final catalog = data.catalog;
    final products = catalog.forApplication(
      _application,
      regionId: location?.regionId ?? 0,
      districtId: location?.districtId ?? 0,
      enrolDate: _enrolDate,
    );
    final product = products.where((p) => p.id == _productId).firstOrNull;
    final chequeSante =
        _application == PolicyApplication.csu &&
        product != null &&
        catalog.isChequeSante(product);

    return PolicyFormScaffold(
      title: context.tr('Policy'),
      actionLabel: context.tr('Save'),
      onAction: () => _save(data, catalog, product),
      children: [
        AppDateField(
          labelText: '${context.tr('Enrolment date')} *',
          value: _enrolDate,
          firstDate: DateTime(2000),
          lastDate: DateTime(2100),
          onChanged: (value) => setState(() {
            _enrolDate = value;
            final stillListed = catalog
                .forApplication(
                  _application,
                  regionId: location?.regionId ?? 0,
                  districtId: location?.districtId ?? 0,
                  enrolDate: value,
                )
                .where((p) => p.id == _productId)
                .firstOrNull;
            if (stillListed == null) _productId = null;
            _recalculate(stillListed, value);
          }),
        ),
        AppDropdownField<int>(
          key: ValueKey('product-${_enrolDate?.toIso8601String()}-$_productId'),
          value: product?.id,
          labelText: '${context.tr('Product')} *',
          items: [
            for (final item in products)
              DropdownMenuItem(value: item.id, child: Text(item.displayName)),
          ],
          onChanged: (value) => setState(() {
            _productId = value;
            final selected = products.where((p) => p.id == value).firstOrNull;
            _recalculate(selected, _enrolDate);
            if (selected == null || !catalog.isChequeSante(selected)) {
              _pregnancyAge = null;
            }
          }),
        ),
        if (chequeSante) ...[
          AppTextField(
            controller: _policyNumber,
            decoration: InputDecoration(
              labelText: context.tr('PolicyNumber'),
              prefixIcon: const Icon(Icons.confirmation_number_outlined),
            ),
          ),
          AppDropdownField<int>(
            value: _pregnancyAge,
            labelText: '${context.tr('PregnancyAge')} *',
            items: [
              for (var week = 1; week < 43; week++)
                DropdownMenuItem(value: week, child: Text('$week')),
            ],
            onChanged: (value) => setState(() => _pregnancyAge = value),
          ),
        ],
        AppDateField(
          labelText: '${context.tr('Start date')} *',
          value: _startDate,
          enabled: !_hasCycle && _existing == null,
          firstDate: DateTime(2000),
          lastDate: DateTime(2100),
          // APK: a new start date is run through getPolicyPeriod again.
          onChanged: (value) => setState(() => _recalculate(product, value)),
        ),
        AppDateField(
          labelText: '${context.tr('Expire date')} *',
          value: _expiryDate,
          firstDate: DateTime(2000),
          lastDate: DateTime(2100),
          onChanged: (value) => setState(() => _expiryDate = value),
        ),
        PolicyValueRow(
          label: context.tr('Policy Value :'),
          value: policyAmount(_value),
        ),
        PolicyValueRow(
          label: context.tr('Officer'),
          value: '${officer.code} - ${officer.name}',
        ),
      ],
    );
  }

  void _save(
    PolicyMasterData data,
    PolicyProductCatalog catalog,
    PolicyProduct? product,
  ) {
    final enrolDate = _enrolDate;
    final start = _startDate;
    final expiry = _expiryDate;
    final officer = ref.read(enrolmentOfficerProvider);
    if (enrolDate == null ||
        product == null ||
        start == null ||
        expiry == null ||
        officer == null) {
      showPolicyMessage(context, PolicyInsureeRules.fieldRequired);
      return;
    }
    final chequeSante =
        _application == PolicyApplication.csu && catalog.isChequeSante(product);
    if (chequeSante && _pregnancyAge == null) {
      showPolicyMessage(context, PolicyInsureeRules.fieldRequired);
      return;
    }
    if (chequeSante) {
      final issue = PolicyCheque.validateStatus(
        data.data.chequeStatus(_policyNumber.text),
      );
      if (issue != null) {
        showPolicyMessage(context, issue);
        return;
      }
    }
    Navigator.pop(
      context,
      PolicyDraft(
        familyId: 0,
        enrolmentDate: enrolDate,
        startDate: start,
        expiryDate: expiry,
        value: _value,
        productId: product.id,
        officerId: officer.id,
        productCode: product.code,
        productName: product.name,
        policyNumber: chequeSante ? _policyNumber.text : null,
        pregnancyAge: chequeSante ? _pregnancyAge : null,
        isChequeSante: chequeSante,
        hasCycle: _hasCycle,
        status: _existing?.status ?? PolicyStatusCode.idle,
        effectiveDate: _existing?.effectiveDate,
        premiums: _existing?.premiums ?? const [],
      ),
    );
  }
}
