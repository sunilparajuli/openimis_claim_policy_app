import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:openimis_claim_policy_app/core/auth/biometric_auth_service.dart';
import 'package:openimis_claim_policy_app/core/localization/app_localizations.dart';
import 'package:openimis_claim_policy_app/feature/shared/providers/user_session_provider.dart';
import 'package:openimis_claim_policy_app/feature/shared/utils/ui_utils.dart';
import 'package:openimis_claim_policy_app/feature/shared/widgets/app_widgets.dart';

/// Turns biometric login on or off. Shown on the Profile and Settings pages.
///
/// Turning it on outside the login page asks for the password once, so a
/// fingerprint sign-in can request a fresh token instead of reusing one that
/// has expired.
class BiometricLoginCard extends ConsumerWidget {
  const BiometricLoginCard({super.key, this.margin});

  final EdgeInsetsGeometry? margin;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final biometricEnabled = ref.watch(biometricEnabledProvider);

    return Semantics(
      identifier: 'biometric_login_toggle',
      child: Card(
        margin: margin,
        child: SwitchListTile(
          value: biometricEnabled.value ?? false,
          onChanged: biometricEnabled.isLoading
              ? null
              : (enable) => enable
                    ? _enable(context, ref)
                    : ref.read(biometricEnabledProvider.notifier).disable(),
          title: Text(context.tr('Biometric Login')),
          subtitle: Text(
            biometricEnabled.value == true
                ? context.tr('Enabled')
                : context.tr('Disabled'),
          ),
          secondary: Icon(
            Icons.fingerprint,
            color: Theme.of(context).colorScheme.primary,
          ),
        ),
      ),
    );
  }

  Future<void> _enable(BuildContext context, WidgetRef ref) async {
    final service = ref.read(biometricAuthServiceProvider);
    final username = ref.read(userSessionProvider).value?.username;

    String? password;
    if (username != null && await service.credentials() == null) {
      if (!context.mounted) return;
      password = await _askPassword(context, username);
      if (password == null || password.isEmpty) return;
    }

    if (!context.mounted) return;
    final enabled = await ref
        .read(biometricEnabledProvider.notifier)
        .enable(reason: context.tr('Authenticate to access openIMIS'));
    if (!enabled) {
      if (context.mounted) {
        showSnackBar(
          context,
          context.tr(
            'Biometrics are unavailable or authentication was cancelled.',
          ),
          type: SnackBarType.error,
        );
      }
      return;
    }
    if (username != null && password != null) {
      await service.saveCredentials(username, password);
    }
  }

  Future<String?> _askPassword(BuildContext context, String username) =>
      showAppBottomSheet<String>(
        context: context,
        builder: (_) => _PasswordSheet(username: username),
      );
}

class _PasswordSheet extends StatefulWidget {
  const _PasswordSheet({required this.username});

  final String username;

  @override
  State<_PasswordSheet> createState() => _PasswordSheetState();
}

class _PasswordSheetState extends State<_PasswordSheet> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AppSheetContent(
    title: Text(context.tr('Biometric Login')),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          context.tr('Enter your password to use your fingerprint for login.'),
        ),
        const SizedBox(height: 16),
        AppTextField(
          initialValue: widget.username,
          labelText: context.tr('Username'),
          enabled: false,
        ),
        const SizedBox(height: 12),
        AppTextField(
          controller: _controller,
          labelText: context.tr('Password'),
          obscureText: true,
          autofocus: true,
          textInputAction: TextInputAction.done,
          onSubmitted: (value) => Navigator.pop(context, value),
        ),
      ],
    ),
    actions: [
      AppButton(
        variant: AppButtonVariant.text,
        onPressed: () => Navigator.pop(context),
        child: Text(context.tr('Cancel')),
      ),
      AppButton(
        variant: AppButtonVariant.primary,
        onPressed: () => Navigator.pop(context, _controller.text),
        child: Text(context.tr('Enable')),
      ),
    ],
  );
}
