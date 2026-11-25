import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:openimis_claim_policy_app/core/localization/app_localizations.dart';
import 'package:openimis_claim_policy_app/core/utils/insuree_number.dart';
import 'package:openimis_claim_policy_app/feature/insuree/presentation/insuree_qr_scanner_page.dart';
import 'package:openimis_claim_policy_app/feature/policies/models/policy_enrollment.dart';
import 'package:openimis_claim_policy_app/feature/policies/models/policy_insuree_rules.dart';
import 'package:openimis_claim_policy_app/feature/policies/presentation/widgets/policy_ui.dart';
import 'package:openimis_claim_policy_app/feature/policies/repositories/enrolment_officer_provider.dart';
import 'package:openimis_claim_policy_app/feature/shared/widgets/app_widgets.dart';

/// APK `Insuree.html`.
///
/// * CSU: only the insurance number (required, max 30, digits only, unique
///   locally) and, for members, the relationship. QR scan is hidden.
/// * VIH: insurance (TARV) number (all-digit numbers rejected) with QR scan,
///   relationship for members, date of birth and gender (required). Names and
///   photo are hidden; the beneficiary is stored with `" "` names.
class InsureeFormPage extends ConsumerStatefulWidget {
  const InsureeFormPage({
    required this.application,
    required this.isHead,
    required this.otherNumbers,
    super.key,
  });

  final PolicyApplication application;
  final bool isHead;

  /// Every other insurance number stored on the device.
  final List<String> otherNumbers;

  @override
  ConsumerState<InsureeFormPage> createState() => _InsureeFormPageState();
}

class _InsureeFormPageState extends ConsumerState<InsureeFormPage> {
  final _number = TextEditingController();
  int? _relationship;
  String? _gender;
  DateTime? _dateOfBirth;

  bool get _hiv => widget.application == PolicyApplication.hiv;

  @override
  void dispose() {
    _number.dispose();
    super.dispose();
  }

  Future<void> _scan() async {
    final value = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => const InsureeQrScannerPage()),
    );
    if (value == null || !mounted) return;
    setState(() => _number.text = InsureeNumber.normalize(value));
  }

  void _save() {
    final requiredMissing =
        PolicyInsureeRules.isBlank(_number.text) ||
        (_hiv && (_gender == null || _dateOfBirth == null));
    if (requiredMissing) {
      showPolicyMessage(context, PolicyInsureeRules.fieldRequired);
      return;
    }
    final issue = PolicyInsureeRules.validateNumber(
      widget.application,
      _number.text,
      otherNumbers: widget.otherNumbers,
    );
    if (issue != null) {
      showPolicyMessage(context, issue);
      // APK: the number is cleared and focused again.
      _number.clear();
      return;
    }
    Navigator.pop(
      context,
      PolicyInsureeDraft(
        chfId: InsureeNumber.normalize(_number.text),
        lastName: _hiv ? hivAnonymousName : '',
        otherNames: _hiv ? hivAnonymousName : '',
        genderId: _hiv ? _gender! : '',
        dateOfBirth: _hiv ? _dateOfBirth : null,
        isHead: widget.isHead,
        relationshipId: widget.isHead ? null : _relationship,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(policyMasterDataProvider);
    final relations = data?.relations ?? const [];
    final genders = data?.genders ?? const [];
    return PolicyFormScaffold(
      title: context.tr(widget.isHead ? 'Head of family' : 'Add Member'),
      actionLabel: context.tr('Save'),
      onAction: _save,
      children: [
        if (!widget.isHead)
          AppDropdownField<int>(
            value: _relationship,
            labelText: context.tr('Relationship'),
            items: [
              for (final option in relations)
                DropdownMenuItem(
                  value: option.value,
                  child: Text(option.label),
                ),
            ],
            onChanged: (value) => setState(() => _relationship = value),
          ),
        AppTextField(
          controller: _number,
          maxLength: PolicyInsureeRules.maxNumberLength,
          keyboardType: _hiv ? TextInputType.text : TextInputType.number,
          inputFormatters: [
            LengthLimitingTextInputFormatter(
              PolicyInsureeRules.maxNumberLength,
            ),
          ],
          decoration: InputDecoration(
            labelText:
                '${context.tr(_hiv ? 'TARV / MPI number' : 'Insurance Number')} *',
            prefixIcon: const Icon(Icons.badge_outlined),
            suffixIcon: _hiv
                ? IconButton(
                    tooltip: context.tr('Scan insuree QR code'),
                    onPressed: _scan,
                    icon: const Icon(Icons.qr_code_scanner_rounded),
                  )
                : null,
          ),
        ),
        if (_hiv) ...[
          AppDateField(
            labelText: '${context.tr('Date of Birth')} *',
            value: _dateOfBirth,
            firstDate: DateTime(1900),
            lastDate: DateTime.now(),
            onChanged: (value) => setState(() => _dateOfBirth = value),
          ),
          AppDropdownField<String>(
            value: _gender,
            labelText: '${context.tr('Gender')} *',
            items: [
              for (final option in genders)
                DropdownMenuItem(
                  value: option.value,
                  child: Text(option.label),
                ),
            ],
            onChanged: (value) => setState(() => _gender = value),
          ),
        ],
      ],
    );
  }
}
