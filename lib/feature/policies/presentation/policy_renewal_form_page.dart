import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:openimis_claim_policy_app/core/localization/app_localizations.dart';
import 'package:openimis_claim_policy_app/core/utils/insuree_number.dart';
import 'package:openimis_claim_policy_app/data/remote/api/error/api_error.dart';
import 'package:openimis_claim_policy_app/feature/insuree/presentation/insuree_qr_scanner_page.dart';
import 'package:openimis_claim_policy_app/feature/policies/models/policy_master_data.dart';
import 'package:openimis_claim_policy_app/feature/policies/models/policy_renewal.dart';
import 'package:openimis_claim_policy_app/feature/policies/presentation/widgets/policy_ui.dart';
import 'package:openimis_claim_policy_app/feature/policies/repositories/enrolment_officer_provider.dart';
import 'package:openimis_claim_policy_app/feature/policies/repositories/offline_policy_enrollment_repository.dart';
import 'package:openimis_claim_policy_app/feature/policies/repositories/policy_renewal_repository.dart';
import 'package:openimis_claim_policy_app/feature/shared/widgets/app_widgets.dart';

/// APK `Renewal` activity: Officer, CHFID (+QR), Receipt, Product code,
/// Amount, Payer, Discontinue. Saving keeps the renewal on the device; the
/// upload and "Discontinue" only send `deletePolicyRenewals`.
///
/// [renewal] is null for "Unlisted Renewal Policies" (officer, CHFID and
/// product are entered by hand; no discontinue).
class PolicyRenewalFormPage extends ConsumerStatefulWidget {
  const PolicyRenewalFormPage({this.renewal, super.key});

  final PolicyRenewal? renewal;

  @override
  ConsumerState<PolicyRenewalFormPage> createState() =>
      _PolicyRenewalFormPageState();
}

class _PolicyRenewalFormPageState extends ConsumerState<PolicyRenewalFormPage> {
  final _officer = TextEditingController();
  final _chfId = TextEditingController();
  final _receipt = TextEditingController();
  final _amount = TextEditingController(text: '0');
  String? _productCode;
  int? _payer;
  bool _discontinue = false;
  bool _busy = false;

  bool get _unlisted => widget.renewal == null;

  @override
  void initState() {
    super.initState();
    _officer.text = ref.read(enrolmentOfficerCodeProvider) ?? '';
    _chfId.text = widget.renewal?.chfId ?? '';
    _productCode = widget.renewal?.productCode;
  }

  @override
  void dispose() {
    for (final controller in [_officer, _chfId, _receipt, _amount]) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _scan() async {
    final value = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => const InsureeQrScannerPage()),
    );
    if (value != null && mounted) setState(() => _chfId.text = value);
  }

  /// APK `Renewal.isValidate`.
  Future<bool> _validate(bool showPayment) async {
    String? missing;
    if (_officer.text.isEmpty) {
      missing = 'Please enter Enrolment Officer Code';
    } else if (_chfId.text.isEmpty) {
      missing = 'Please Enter the Insuree number';
    } else if (showPayment && _receipt.text.isEmpty) {
      missing = 'Please enter Receipt No.';
    } else if (_productCode == null || _productCode!.isEmpty) {
      missing = 'Please enter product code';
    } else if (showPayment && _amount.text.isEmpty) {
      missing = 'Please enter amount';
    }
    if (missing != null) {
      await showPolicyMessage(context, missing);
      return false;
    }
    if (!showPayment) return true;
    final check = await ref
        .read(policyRenewalRepositoryProvider)
        .checkReceipt(receiptNo: _receipt.text, chfId: _chfId.text);
    if (!mounted) return false;
    switch (check) {
      case ReceiptCheck.accepted:
        return true;
      case ReceiptCheck.alreadyUsed:
        await showPolicyMessage(
          context,
          'This receipt number is already used.',
        );
        return false;
      case ReceiptCheck.loginRequired:
        await showPolicyMessage(
          context,
          'Please login first, to check receipt number.',
        );
        return false;
    }
  }

  OfflinePolicyRenewal _record({required bool discontinue}) {
    final now = DateTime.now();
    return OfflinePolicyRenewal(
      id: 'renewal-${widget.renewal?.id ?? 0}-${now.microsecondsSinceEpoch}',
      renewalId: widget.renewal?.id ?? 0,
      renewalUuid: widget.renewal?.uuid ?? '',
      officerCode: _officer.text,
      chfId: InsureeNumber.normalize(_chfId.text),
      receiptNo: _receipt.text,
      productCode: _productCode ?? '',
      amount: _amount.text,
      date: now,
      discontinue: discontinue,
      payerId: _payer,
      createdAt: now,
    );
  }

  Future<void> _submit(bool showPayment) async {
    if (_discontinue) return;
    setState(() => _busy = true);
    final valid = await _validate(showPayment);
    if (!mounted) return;
    if (!valid) {
      setState(() => _busy = false);
      return;
    }
    await ref
        .read(offlinePolicyEnrollmentRepositoryProvider)
        .saveRenewal(_record(discontinue: false));
    if (!mounted) return;
    await showPolicyMessage(
      context,
      'Renewal saved offline and ready to synchronize.',
      type: AppFeedbackType.success,
    );
    if (mounted) Navigator.pop(context, true);
  }

  /// APK `DiscontinuePolicy`: online, `deletePolicyRenewals` now; offline,
  /// the renewal is kept on the device and deleted by the next upload.
  Future<void> _onDiscontinue(bool? value) async {
    if (value != true) return;
    setState(() => _discontinue = true);
    final confirmed = await showPolicyChoiceSheet<bool>(
      context: context,
      message: 'Do you want to discontinue this policy?',
      choices: const [
        PolicyChoice('No', false),
        PolicyChoice('Yes', true, primary: true),
      ],
    );
    if (!mounted) return;
    if (confirmed != true) {
      setState(() => _discontinue = false);
      return;
    }
    setState(() => _busy = true);
    final repository = ref.read(offlinePolicyEnrollmentRepositoryProvider);
    final record = _record(discontinue: true);
    try {
      await ref
          .read(policyRenewalRepositoryProvider)
          .deleteRenewal(widget.renewal!.uuid);
      // Already sent: kept only so the list hides it (APK DeleteRow).
      await repository.saveRenewal(record);
      await repository.markRenewalSynced(record.id);
    } on ApiError catch (error) {
      if (error.type == ApiErrorType.network ||
          error.type == ApiErrorType.timeout) {
        await repository.saveRenewal(record);
      } else {
        if (!mounted) return;
        setState(() {
          _busy = false;
          _discontinue = false;
        });
        await showPolicyMessage(context, error.userMessage);
        return;
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _discontinue = false;
      });
      await showPolicyMessage(context, '$error');
      return;
    }
    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(policyMasterDataProvider);
    final showPayment = data?.rules.showPaymentOption ?? true;
    final officer = data?.officerByCode(_officer.text);
    final location = data?.officerRegionDistrict(officer);
    final payers =
        data?.payers(location?.regionId, location?.districtId) ??
        const <PolicyPayer>[];
    final products = _unlisted && data != null
        ? data.catalog.available(
            regionId: location?.regionId ?? 0,
            districtId: location?.districtId ?? 0,
          )
        : const [];
    return PolicyFormScaffold(
      title: context.tr('Policy Renewal Form'),
      actionLabel: context.tr('Save'),
      busy: _busy,
      onAction: _discontinue ? null : () => _submit(showPayment),
      children: [
        AppTextField(
          controller: _officer,
          readOnly: !_unlisted,
          decoration: InputDecoration(labelText: context.tr('Officer')),
          onChanged: (_) => setState(() {}),
        ),
        AppTextField(
          controller: _chfId,
          readOnly: !_unlisted,
          decoration: InputDecoration(
            labelText: context.tr('Insurance Number'),
            suffixIcon: IconButton(
              tooltip: context.tr('Scan insuree QR code'),
              onPressed: _scan,
              icon: const Icon(Icons.qr_code_scanner_rounded),
            ),
          ),
        ),
        if (showPayment)
          AppTextField(
            controller: _receipt,
            decoration: InputDecoration(labelText: context.tr('Receipt')),
          ),
        if (_unlisted)
          AppDropdownField<String>(
            value: products.any((p) => p.code == _productCode)
                ? _productCode
                : null,
            labelText: context.tr('Product'),
            items: [
              for (final product in products)
                DropdownMenuItem(
                  value: product.code,
                  child: Text(product.displayName),
                ),
            ],
            onChanged: (value) => setState(() => _productCode = value),
          )
        else
          AppTextField(
            initialValue: _productCode,
            readOnly: true,
            decoration: InputDecoration(labelText: context.tr('Product')),
          ),
        if (showPayment) ...[
          AppTextField(
            controller: _amount,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(labelText: context.tr('Amount')),
          ),
          AppDropdownField<int>(
            value: payers.any((payer) => payer.id == _payer) ? _payer : null,
            labelText: context.tr('Payer'),
            items: [
              for (final payer in payers)
                DropdownMenuItem(value: payer.id, child: Text(payer.name)),
            ],
            onChanged: (value) => setState(() => _payer = value),
          ),
        ],
        if (!_unlisted)
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            value: _discontinue,
            title: Text(context.tr('Discontinue')),
            onChanged: _busy ? null : _onDiscontinue,
          ),
      ],
    );
  }
}
