import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:openimis_claim_policy_app/core/localization/app_localizations.dart';
import 'package:openimis_claim_policy_app/feature/policies/models/offline_policy_enrollment.dart';
import 'package:openimis_claim_policy_app/feature/policies/models/policy_enrollment.dart';
import 'package:openimis_claim_policy_app/feature/policies/models/policy_insuree_rules.dart';
import 'package:openimis_claim_policy_app/feature/policies/models/policy_master_data.dart';
import 'package:openimis_claim_policy_app/feature/policies/presentation/widgets/policy_ui.dart';
import 'package:openimis_claim_policy_app/feature/policies/repositories/enrolment_officer_provider.dart';
import 'package:openimis_claim_policy_app/feature/policies/repositories/offline_policy_enrollment_repository.dart';
import 'package:openimis_claim_policy_app/feature/shared/widgets/app_widgets.dart';

/// APK `Premium.html` / `Premium.js`: payer (optional, not sent), category
/// (photo fee or contribution), amount, receipt (unique on the device), pay
/// date and pay type (C/M/B). Saving a contribution updates the local policy
/// status and effective date as `UpdatePolicy` does.
///
/// Pops the updated [PolicyDraft].
class PremiumFormPage extends ConsumerStatefulWidget {
  const PremiumFormPage({
    required this.enrollment,
    required this.policyIndex,
    this.premiumIndex,
    super.key,
  });

  final OfflinePolicyEnrollment enrollment;
  final int policyIndex;
  final int? premiumIndex;

  @override
  ConsumerState<PremiumFormPage> createState() => _PremiumFormPageState();
}

enum _Category { photoFee, contribution }

class _PremiumFormPageState extends ConsumerState<PremiumFormPage> {
  final _amount = TextEditingController();
  final _receipt = TextEditingController();
  int? _payer;
  _Category? _category;
  DateTime? _payDate;
  String? _payType;
  bool _busy = false;
  bool _coveredChecked = false;

  PolicyDraft get _policy => widget.enrollment.policies[widget.policyIndex];
  PolicyPremiumDraft? get _existing => widget.premiumIndex == null
      ? null
      : _policy.premiums[widget.premiumIndex!];

  /// APK `getPolicyVal - getSumPrem`.
  num get _currentBalance => _policy.value - _policy.premiumTotal;

  num get _amountValue => num.tryParse(_amount.text.trim()) ?? 0;

  /// APK `spBalance` after the amount change event.
  num get _balance {
    if (_category == _Category.photoFee) return _currentBalance;
    final previous = _existing?.amount ?? 0;
    return _currentBalance + previous - _amountValue;
  }

  @override
  void initState() {
    super.initState();
    final existing = _existing;
    if (existing != null) {
      _amount.text = policyAmount(existing.amount);
      _receipt.text = existing.receipt;
      _payer = existing.payerId;
      _category = existing.isPhotoFee
          ? _Category.photoFee
          : _Category.contribution;
      _payDate = existing.payDate;
      _payType = existing.payType;
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) => _checkCovered());
    }
  }

  @override
  void dispose() {
    _amount.dispose();
    _receipt.dispose();
    super.dispose();
  }

  /// APK: "Price of the policy is covered. Do you still want to add
  /// contribution?"
  Future<void> _checkCovered() async {
    if (_coveredChecked || _currentBalance > 0) return;
    _coveredChecked = true;
    final proceed = await showPolicyChoiceSheet<bool>(
      context: context,
      message:
          'Price of the policy is covered. Do you still want to add contribution?',
      choices: const [
        PolicyChoice('No', false),
        PolicyChoice('Yes', true, primary: true),
      ],
    );
    if (proceed != true && mounted) Navigator.pop(context);
  }

  void _onCategory(_Category? value) {
    setState(() {
      _category = value;
      if (value == _Category.contribution) {
        final balance = _currentBalance + (_existing?.amount ?? 0);
        _amount.text = policyAmount(balance < 0 ? 0 : balance);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(policyMasterDataProvider);
    final officer = ref.watch(enrolmentOfficerProvider);
    final location = data?.officerRegionDistrict(officer);
    final payers =
        data?.payers(location?.regionId, location?.districtId) ??
        const <PolicyPayer>[];
    final adjustability = _totalAmountControl(data);
    final contribution = _category == _Category.photoFee
        ? 0
        : _amountValue + (_policy.contribution - (_existing?.amount ?? 0));
    return PolicyFormScaffold(
      title: context.tr('Contribution'),
      actionLabel: context.tr('Save'),
      busy: _busy,
      onAction: _save,
      children: [
        AppDropdownField<int>(
          value: payers.any((payer) => payer.id == _payer) ? _payer : null,
          labelText: context.tr('Payer'),
          items: [
            for (final payer in payers)
              DropdownMenuItem(value: payer.id, child: Text(payer.name)),
          ],
          onChanged: (value) => setState(() => _payer = value),
        ),
        AppDropdownField<_Category>(
          value: _category,
          labelText: context.tr('Contribution category'),
          items: [
            DropdownMenuItem(
              value: _Category.photoFee,
              child: Text(context.tr('Photo fee')),
            ),
            DropdownMenuItem(
              value: _Category.contribution,
              child: Text(context.tr('Contribution')),
            ),
          ],
          onChanged: _onCategory,
        ),
        AppTextField(
          key: ValueKey('amount-$_category'),
          controller: _amount,
          readOnly: adjustability == 'M' || adjustability == 'R',
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(labelText: '${context.tr('Amount')} *'),
          onChanged: (_) => setState(() {
            // APK: typing without a category clears the amount.
            if (_category == null) _amount.clear();
          }),
        ),
        AppTextField(
          controller: _receipt,
          decoration: InputDecoration(labelText: '${context.tr('Receipt')} *'),
        ),
        AppDateField(
          labelText: '${context.tr('Payment Date')} *',
          value: _payDate,
          firstDate: DateTime(2000),
          lastDate: DateTime(2100),
          onChanged: (value) => setState(() => _payDate = value),
        ),
        AppDropdownField<String>(
          value: _payType,
          labelText: '${context.tr('Payment Type')} *',
          items: [
            DropdownMenuItem(value: 'C', child: Text(context.tr('Cash'))),
            DropdownMenuItem(
              value: 'M',
              child: Text(context.tr('Mobile Phone')),
            ),
            DropdownMenuItem(
              value: 'B',
              child: Text(context.tr('Bank Transfer')),
            ),
          ],
          onChanged: (value) => setState(() => _payType = value),
        ),
        PolicyValueRow(
          label: context.tr('Contribution :'),
          value: policyAmount(contribution),
        ),
        PolicyValueRow(
          label: context.tr('Balance : '),
          value: policyAmount(_balance),
        ),
        PolicyValueRow(
          label: context.tr('Policy Value :'),
          value: policyAmount(_policy.value),
        ),
      ],
    );
  }

  /// APK `getSpecificControlHtml("TotalAmount")` (default `O`).
  static String _totalAmountControl(PolicyMasterData? data) {
    for (final record in data?.data.records('controls') ?? const []) {
      final values = MasterValues(record.values);
      if (values.string(const ['FieldName']) == 'TotalAmount') {
        return values.string(const ['Adjustibility']) ?? 'O';
      }
    }
    return 'O';
  }

  Future<void> _save() async {
    final payDate = _payDate;
    final payType = _payType;
    if (PolicyInsureeRules.isBlank(_amount.text) ||
        _receipt.text.isEmpty ||
        payDate == null ||
        payType == null) {
      await showPolicyMessage(context, PolicyInsureeRules.fieldRequired);
      return;
    }
    setState(() => _busy = true);
    final unique =
        _existing != null ||
        await ref
            .read(offlinePolicyEnrollmentRepositoryProvider)
            .isReceiptUnique(_receipt.text);
    if (!mounted) return;
    setState(() => _busy = false);
    if (!unique) {
      await showPolicyMessage(context, 'Receipt number must be unique');
      return;
    }

    final premium = PolicyPremiumDraft(
      localId: _existing?.localId ?? widget.enrollment.nextPremiumId,
      amount: _amountValue,
      receipt: _receipt.text,
      payDate: payDate,
      payType: payType,
      isPhotoFee: _category == _Category.photoFee,
      payerId: _payer,
    );
    if (_category == _Category.photoFee) {
      _finish(premium, status: null);
      return;
    }
    final balance = _balance;
    final isNew = _existing == null;
    if (isNew && balance > 0) {
      final maxInstallments =
          ref
              .read(policyMasterDataProvider)
              ?.products
              .where((p) => p.id == _policy.productId)
              .firstOrNull
              ?.maxInstallments ??
          0;
      final installments = _policy.premiums.where((p) => !p.isPhotoFee).length;
      if (installments < maxInstallments &&
          installments == maxInstallments - 1) {
        final status = await showPolicyChoiceSheet<int>(
          context: context,
          message:
              'This is the last installment according to the product definition. Price of the policy not covered yet. Please select action to perform.',
          choices: const [
            PolicyChoice('No', 0),
            PolicyChoice('Wait', PolicyStatusCode.idle),
            PolicyChoice('Suspend', PolicyStatusCode.suspended),
            PolicyChoice('Enforce', PolicyStatusCode.active, primary: true),
          ],
        );
        if (status == null || status == 0 || !mounted) return;
        _finish(premium, status: status);
        return;
      }
      final status = await showPolicyChoiceSheet<int>(
        context: context,
        message:
            'Price of the policy not covered yet. Please select action to perform.',
        choices: const [
          PolicyChoice('No', 0),
          PolicyChoice('Ok', PolicyStatusCode.idle),
          PolicyChoice('Enforce', PolicyStatusCode.active, primary: true),
        ],
      );
      if (status == null || status == 0 || !mounted) return;
      _finish(premium, status: status);
      return;
    }
    if (balance < 0) {
      final ok = await showPolicyChoiceSheet<bool>(
        context: context,
        message: 'Contribution exceeds the price of the policy',
        choices: const [
          PolicyChoice('Cancel', false),
          PolicyChoice('Ok', true, primary: true),
        ],
      );
      if (ok != true || !mounted) return;
      _finish(premium, status: PolicyStatusCode.active);
      return;
    }
    _finish(
      premium,
      status: balance > 0 ? PolicyStatusCode.idle : PolicyStatusCode.active,
    );
  }

  /// APK `SavePremiums` + `UpdatePolicy(PolicyId, PayDate, status)`: the
  /// effective date is the pay date when after the start date, else the start.
  void _finish(PolicyPremiumDraft premium, {required int? status}) {
    final premiums = [..._policy.premiums];
    final index = widget.premiumIndex;
    if (index == null) {
      premiums.add(premium);
    } else {
      premiums[index] = premium;
    }
    var policy = _policy.copyWith(premiums: List.unmodifiable(premiums));
    if (status != null) {
      policy = policy.copyWith(
        status: status,
        effectiveDate: premium.payDate.isAfter(policy.startDate)
            ? premium.payDate
            : policy.startDate,
      );
    }
    Navigator.pop(context, policy);
  }
}
