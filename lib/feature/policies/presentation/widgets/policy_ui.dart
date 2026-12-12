import 'package:flutter/material.dart';
import 'package:openimis_claim_policy_app/core/localization/app_localizations.dart';
import 'package:openimis_claim_policy_app/feature/shared/widgets/app_widgets.dart';

/// Form page layout shared by the policy entry screens: scrolling fields and
/// actions kept above the keyboard.
class PolicyFormScaffold extends StatelessWidget {
  const PolicyFormScaffold({
    super.key,
    required this.title,
    required this.children,
    required this.actionLabel,
    required this.onAction,
    this.formKey,
    this.busy = false,
    this.actionIcon = Icons.save_outlined,
  });

  final String title;
  final List<Widget> children;
  final String actionLabel;
  final VoidCallback? onAction;
  final GlobalKey<FormState>? formKey;
  final bool busy;
  final IconData actionIcon;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final body = ListView(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 32),
      children: [
        for (final child in children) ...[child, const SizedBox(height: 12)],
      ],
    );
    return Scaffold(
      appBar: AppAppBar(title: Text(title)),
      body: SafeArea(
        child: formKey == null ? body : Form(key: formKey, child: body),
      ),
      bottomNavigationBar: AnimatedPadding(
        duration: const Duration(milliseconds: 180),
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: SafeArea(
          top: false,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: theme.colorScheme.surface,
              boxShadow: const [
                BoxShadow(
                  color: Color(0x14000000),
                  blurRadius: 16,
                  offset: Offset(0, -4),
                ),
              ],
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              child: Row(
                children: [
                  Expanded(
                    child: AppButton(
                      variant: AppButtonVariant.secondary,
                      onPressed: () => Navigator.pop(context),
                      label: Text(context.tr('Cancel')),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    flex: 2,
                    child: AppButton(
                      onPressed: busy ? null : onAction,
                      isLoading: busy,
                      icon: Icon(actionIcon),
                      label: Text(actionLabel),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Read-only labelled value (APK `<span datafield=...>`).
class PolicyValueRow extends StatelessWidget {
  const PolicyValueRow({super.key, required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: Text(
          label,
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ),
      Text(
        value,
        style: Theme.of(
          context,
        ).textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w600),
      ),
    ],
  );
}

/// Choice of the APK jQuery dialogs (Ok / Wait / Suspend / Enforce / No).
class PolicyChoice<T> {
  const PolicyChoice(this.label, this.value, {this.primary = false});
  final String label;
  final T value;
  final bool primary;
}

Future<T?> showPolicyChoiceSheet<T>({
  required BuildContext context,
  required String message,
  required List<PolicyChoice<T>> choices,
  String title = 'Confirm',
}) => showAppBottomSheet<T>(
  context: context,
  builder: (sheetContext) => AppSheetContent(
    title: Text(context.tr(title)),
    content: Text(context.tr(message)),
    actions: [
      for (final choice in choices)
        AppButton(
          variant: choice.primary
              ? AppButtonVariant.primary
              : AppButtonVariant.text,
          onPressed: () => Navigator.pop(sheetContext, choice.value),
          label: Text(context.tr(choice.label)),
        ),
    ],
  ),
);

/// APK `ShowDialog(message)`.
Future<void> showPolicyMessage(
  BuildContext context,
  String message, {
  AppFeedbackType type = AppFeedbackType.warning,
}) => showAppFeedbackDialog(
  context: context,
  type: type,
  message: context.tr(message),
);

String policyDisplayDate(DateTime? value) {
  if (value == null) return '';
  return '${value.year.toString().padLeft(4, '0')}-'
      '${value.month.toString().padLeft(2, '0')}-'
      '${value.day.toString().padLeft(2, '0')}';
}

String policyAmount(num value) => value == value.roundToDouble()
    ? value.toInt().toString()
    : value.toStringAsFixed(2);
