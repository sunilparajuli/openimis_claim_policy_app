import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:openimis_claim_policy_app/core/localization/app_localizations.dart';
import 'package:openimis_claim_policy_app/feature/policies/models/policy_master_data.dart';
import 'package:openimis_claim_policy_app/feature/policies/presentation/widgets/policy_ui.dart';
import 'package:openimis_claim_policy_app/feature/policies/repositories/enrolment_officer_provider.dart';
import 'package:openimis_claim_policy_app/feature/shared/widgets/app_widgets.dart';

/// APK `ShowEnrolmentOfficerDialog`: asks for the enrolment officer code until
/// a code of the downloaded officers is entered. Returns null when the user
/// cancels or master data is missing.
Future<PolicyOfficer?> ensureEnrolmentOfficer(
  BuildContext context,
  WidgetRef ref,
) async {
  final current = ref.read(enrolmentOfficerProvider);
  if (current != null) return current;
  if (ref.read(policyMasterDataProvider) == null) {
    await showPolicyMessage(
      context,
      'Synchronize master data before enrolling a beneficiary.',
    );
    return null;
  }
  final accepted = await showAppBottomSheet<bool>(
    context: context,
    isDismissible: false,
    builder: (_) => const _OfficerCodeSheet(),
  );
  if (accepted != true) return null;
  return ref.read(enrolmentOfficerProvider);
}

class _OfficerCodeSheet extends ConsumerStatefulWidget {
  const _OfficerCodeSheet();

  @override
  ConsumerState<_OfficerCodeSheet> createState() => _OfficerCodeSheetState();
}

class _OfficerCodeSheetState extends ConsumerState<_OfficerCodeSheet> {
  final _code = TextEditingController();
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final valid = await ref
        .read(enrolmentOfficerCodeProvider.notifier)
        .configure(_code.text);
    if (!mounted) return;
    if (valid) {
      Navigator.pop(context, true);
      return;
    }
    setState(() {
      _busy = false;
      _error = context.tr('Incorrect Enrolment Officer code');
    });
  }

  @override
  Widget build(BuildContext context) => AppSheetContent(
    showCloseButton: false,
    title: Text(context.tr('Enrolment officer code')),
    content: AppTextField(
      controller: _code,
      autofocus: true,
      decoration: InputDecoration(
        labelText: context.tr('Enrolment officer code'),
        prefixIcon: const Icon(Icons.badge_outlined),
        errorText: _error,
      ),
      onSubmitted: (_) => _submit(),
    ),
    actions: [
      AppButton(
        variant: AppButtonVariant.text,
        onPressed: () => Navigator.pop(context, false),
        label: Text(context.tr('Cancel')),
      ),
      AppButton(
        onPressed: _busy ? null : _submit,
        isLoading: _busy,
        label: Text(context.tr('Ok')),
      ),
    ],
  );
}
