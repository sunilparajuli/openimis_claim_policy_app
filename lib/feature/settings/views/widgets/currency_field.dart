import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:openimis_claim_policy_app/core/config/currency_provider.dart';
import 'package:openimis_claim_policy_app/core/localization/app_localizations.dart';
import 'package:openimis_claim_policy_app/feature/shared/widgets/app_widgets.dart';

/// Display currency picker. Shown on the Profile and Settings pages.
class CurrencyField extends ConsumerWidget {
  const CurrencyField({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final currency = ref.watch(currencyProvider);

    return Semantics(
      identifier: 'currency_selection',
      child: AppDropdownField<String>(
        key: ValueKey(currency.value),
        value: currency.value ?? 'USD',
        isExpanded: true,
        decoration: InputDecoration(
          labelText: context.tr('Currency'),
          helperText: context.tr(
            'Display currency only; amounts are not converted.',
          ),
        ),
        items: currencies.entries
            .map(
              (entry) => DropdownMenuItem(
                value: entry.key,
                child: Text('${entry.key} — ${context.tr(entry.value)}'),
              ),
            )
            .toList(),
        onChanged: currency.isLoading
            ? null
            : (code) async {
                if (code == null) return;
                try {
                  await ref.read(currencyProvider.notifier).select(code);
                } catch (_) {
                  if (context.mounted) {
                    showAppFeedbackDialog(
                      context: context,
                      type: AppFeedbackType.error,
                      message: context.tr(
                        'Unable to save currency. Please try again.',
                      ),
                    );
                  }
                }
              },
      ),
    );
  }
}
