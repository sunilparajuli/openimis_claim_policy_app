import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:openimis_claim_policy_app/feature/claims/models/claim_master_data.dart';
import 'package:openimis_claim_policy_app/feature/claims/presentation/claim_setup_sheet.dart';
import 'package:openimis_claim_policy_app/feature/claims/repositories/claim_setup_repository.dart';
import 'package:openimis_claim_policy_app/feature/shared/providers/user_session_provider.dart';
import 'package:openimis_claim_policy_app/feature/shared/widgets/app_widgets.dart';

/// Ensures Claims-specific master data is configured without coupling it to
/// the shared openIMIS login used by the Policies application.
Future<bool> ensureClaimAdministratorConfigured(
  BuildContext context,
  WidgetRef ref,
) async {
  final session = ref.read(userSessionProvider).value;
  final savedCode = session?.claimAdminCode;
  if (savedCode?.isNotEmpty == true) {
    if (ref.read(claimMasterDataStoreProvider).value?.isComplete == true) {
      return true;
    }
    // After an app restart only the saved file has the catalogue; use it
    // instead of downloading again. Refreshing is done from Synchronize.
    final saved = await ref
        .read(claimSetupRepositoryProvider)
        .restoreSaved(savedCode!);
    if (saved != null) return context.mounted;
  }
  if (!context.mounted) return false;

  final result = await showAppBottomSheet<ClaimMasterData>(
    context: context,
    isDismissible: false,
    enableDrag: false,
    builder: (_) => ClaimSetupSheet(
      initialCode: savedCode,
      synchronizeOnOpen: savedCode?.isNotEmpty == true,
    ),
  );
  if (result == null || !context.mounted) return false;

  final admin = result.administrator;
  await ref
      .read(userSessionProvider.notifier)
      .configureClaimAdministrator(
        code: admin.code,
        name: admin.displayName,
        healthFacilityCode: admin.healthFacilityCode,
        healthFacilityName: admin.healthFacilityName,
      );
  return context.mounted;
}

/// Downloads the claims catalogue again for the configured administrator
/// (APK Synchronize -> Download master data) and saves it for offline use.
Future<void> refreshClaimCatalogue(BuildContext context, WidgetRef ref) async {
  final code = ref.read(userSessionProvider).value?.claimAdminCode;
  final result = await showAppBottomSheet<ClaimMasterData>(
    context: context,
    isDismissible: false,
    enableDrag: false,
    builder: (_) => ClaimSetupSheet(
      initialCode: code,
      synchronizeOnOpen: code?.isNotEmpty == true,
      refresh: true,
    ),
  );
  if (result == null || !context.mounted) return;
  final admin = result.administrator;
  await ref
      .read(userSessionProvider.notifier)
      .configureClaimAdministrator(
        code: admin.code,
        name: admin.displayName,
        healthFacilityCode: admin.healthFacilityCode,
        healthFacilityName: admin.healthFacilityName,
      );
}
