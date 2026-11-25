import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:openimis_claim_policy_app/core/localization/app_localizations.dart';
import 'package:openimis_claim_policy_app/feature/settings/data/app_log_store.dart';
import 'package:openimis_claim_policy_app/feature/settings/data/app_update_repository.dart';
import 'package:openimis_claim_policy_app/feature/settings/data/archive_password_store.dart';
import 'package:openimis_claim_policy_app/feature/shared/widgets/app_widgets.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

/// Claims `SettingsActivity` (ZIP) / Policies `Settings.html` (RAR):
/// password field with "Save", and "Set the default password".
class ArchivePasswordCard extends ConsumerStatefulWidget {
  const ArchivePasswordCard({super.key, required this.kind});

  final ArchivePasswordKind kind;

  @override
  ConsumerState<ArchivePasswordCard> createState() =>
      _ArchivePasswordCardState();
}

class _ArchivePasswordCardState extends ConsumerState<ArchivePasswordCard> {
  final _controller = TextEditingController();
  bool _obscure = true;
  bool _busy = false;

  bool get _isZip => widget.kind == ArchivePasswordKind.claimsZip;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final password = _controller.text;
    if (password.isEmpty) {
      await showAppFeedbackDialog(
        context: context,
        type: AppFeedbackType.warning,
        message: context.tr(
          _isZip ? 'Zip password required' : 'Rar password required',
        ),
      );
      return;
    }
    await _run(
      () => ref.read(archivePasswordStoreProvider).save(widget.kind, password),
      'Password has been changed',
    );
    if (mounted) _controller.clear();
  }

  Future<void> _reset() => _run(
    () => ref.read(archivePasswordStoreProvider).resetToDefault(widget.kind),
    _isZip
        ? 'Password has been changed to the default zip password'
        : 'Password has been changed to the default rar password',
  );

  Future<void> _run(Future<void> Function() action, String message) async {
    setState(() => _busy = true);
    try {
      await action();
      ref.invalidate(archivePasswordProvider(widget.kind));
      if (!mounted) return;
      await showAppFeedbackDialog(
        context: context,
        type: AppFeedbackType.success,
        message: context.tr(message),
      );
    } catch (error) {
      if (!mounted) return;
      await showAppFeedbackDialog(
        context: context,
        type: AppFeedbackType.error,
        message: error.toString(),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AppFormCard(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      icon: Icons.lock_outline_rounded,
      title: context.tr(
        _isZip ? 'Claims ZIP password' : 'Policies RAR password',
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppTextField(
            controller: _controller,
            labelText: context.tr(_isZip ? 'ZIP Password' : 'RAR Password'),
            obscureText: _obscure,
            enabled: !_busy,
            suffixIcon: IconButton(
              tooltip: context.tr('Show password'),
              icon: Icon(_obscure ? Icons.visibility : Icons.visibility_off),
              onPressed: () => setState(() => _obscure = !_obscure),
            ),
            onSubmitted: (_) => _save(),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 12,
            runSpacing: 8,
            alignment: WrapAlignment.end,
            children: [
              AppButton(
                variant: AppButtonVariant.secondary,
                onPressed: _busy ? null : _reset,
                label: Text(
                  context.tr(
                    _isZip
                        ? 'Set the default ZIP password'
                        : 'Set the default RAR password',
                  ),
                ),
              ),
              AppButton(
                isLoading: _busy,
                onPressed: _save,
                label: Text(context.tr('Save')),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Policies APK `Settings.html` log section (shown when logging is on).
class AppLogsCard extends StatelessWidget {
  const AppLogsCard({super.key});

  Future<void> _export(BuildContext context) async {
    final confirmed = await showAppConfirmationSheet(
      context: context,
      title: context.tr('Export logs'),
      message: context.tr('Do you want to export logs?'),
      confirmLabel: context.tr('Export logs'),
      cancelLabel: context.tr('Cancel'),
      icon: Icons.ios_share_rounded,
    );
    if (confirmed != true || !context.mounted) return;
    try {
      final File zip = await AppLogStore.instance.exportZip();
      if (!context.mounted) return;
      final box = context.findRenderObject() as RenderBox?;
      await SharePlus.instance.share(
        ShareParams(
          title: context.tr('Export logs'),
          files: [XFile(zip.path, mimeType: 'application/zip')],
          sharePositionOrigin: box == null
              ? null
              : box.localToGlobal(Offset.zero) & box.size,
        ),
      );
    } catch (error) {
      if (!context.mounted) return;
      await showAppFeedbackDialog(
        context: context,
        type: AppFeedbackType.error,
        message: error.toString(),
      );
    }
  }

  Future<void> _clear(BuildContext context) async {
    final confirmed = await showAppConfirmationSheet(
      context: context,
      title: context.tr('Clear logs'),
      message: context.tr('Do you want to clear logs?'),
      confirmLabel: context.tr('Clear logs'),
      cancelLabel: context.tr('Cancel'),
      icon: Icons.delete_sweep_outlined,
      destructive: true,
    );
    if (confirmed != true) return;
    await AppLogStore.instance.clear();
  }

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Column(
        children: [
          ListTile(
            leading: Icon(Icons.ios_share_rounded, color: primary),
            title: Text(context.tr('Export all logs')),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => _export(context),
          ),
          const Divider(height: 1),
          ListTile(
            leading: Icon(Icons.delete_sweep_outlined, color: primary),
            title: Text(context.tr('Clear all logs')),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => _clear(context),
          ),
        ],
      ),
    );
  }
}

final _packageInfoProvider = FutureProvider<PackageInfo>(
  (ref) => PackageInfo.fromPlatform(),
);

/// APK About version line and "Check update".
class AppVersionTiles extends ConsumerStatefulWidget {
  const AppVersionTiles({super.key});

  @override
  ConsumerState<AppVersionTiles> createState() => _AppVersionTilesState();
}

class _AppVersionTilesState extends ConsumerState<AppVersionTiles> {
  bool _checking = false;

  Future<void> _checkUpdate() async {
    setState(() => _checking = true);
    try {
      final info = await ref.read(appUpdateRepositoryProvider).check();
      if (!mounted) return;
      setState(() => _checking = false);
      if (!info.updateAvailable) {
        await showAppFeedbackDialog(
          context: context,
          type: AppFeedbackType.info,
          message: context.tr('No update available'),
        );
        return;
      }
      final url = info.downloadUrl;
      await showAppFeedbackDialog(
        context: context,
        type: AppFeedbackType.info,
        title: context.tr('Update available'),
        message: '${context.tr('Version')} : ${info.latestVersion}',
        actionLabel: url == null ? null : context.tr('Download'),
        onAction: url == null
            ? null
            : () => launchUrl(
                Uri.parse(url),
                mode: LaunchMode.externalApplication,
              ),
      );
    } catch (error) {
      if (!mounted) return;
      setState(() => _checking = false);
      await showAppFeedbackDialog(
        context: context,
        type: AppFeedbackType.error,
        message: '${context.tr('Error')}: $error',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    final package = ref.watch(_packageInfoProvider).value;
    return Column(
      children: [
        ListTile(
          leading: Icon(Icons.info_outline_rounded, color: primary),
          title: Text(context.tr('Version')),
          subtitle: Text(
            package == null
                ? '—'
                : '${package.version} (${package.buildNumber})',
          ),
        ),
        const Divider(height: 1),
        ListTile(
          leading: Icon(Icons.system_update_outlined, color: primary),
          title: Text(context.tr('Check update')),
          trailing: _checking
              ? const AppLoadingIndicator(size: 20, inline: true)
              : const Icon(Icons.chevron_right),
          onTap: _checking ? null : _checkUpdate,
        ),
      ],
    );
  }
}
