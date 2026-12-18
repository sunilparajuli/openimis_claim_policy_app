import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:openimis_claim_policy_app/core/native/native_bridge.dart';
import 'package:openimis_claim_policy_app/core/monitoring/error_reporting.dart';
import 'package:openimis_claim_policy_app/data/app_providers/app_provider.dart';
import 'package:openimis_claim_policy_app/data/remote/api/client/api_config.dart';
import 'package:openimis_claim_policy_app/feature/policies/data/demo/demo_policy_repositories.dart';
import 'package:openimis_claim_policy_app/feature/settings/data/app_log_store.dart';
import 'package:openimis_claim_policy_app/feature/shared/app_flavour/app_config.dart';

import 'package:openimis_claim_policy_app/my_app.dart';

void sharedMain(AppConfig appConfig, {List overrides = const []}) async {
  // Settings > Logs (Policies APK debug log files).
  AppLogStore.instance.install();
  await init(appConfig);
  // Listed under Settings > licences (bundled onboarding font).
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(const [
      'Dancing Script',
    ], await rootBundle.loadString('assets/licenses/DancingScript-OFL.txt'));
  });

  final allOverrides = [
    appProvider.overrideWithValue(
      ApiConfig(
        appConfig.apiBaseUrl,
        apiKey: appConfig.appApiKey,
        demoMode: appConfig.dataMode == AppDataMode.demo,
      ),
    ),
    appConfigProvider.overrideWithValue(appConfig),
    // Demo mode swaps whole repositories instead of faking HTTP responses.
    if (appConfig.dataMode == AppDataMode.demo)
      ...demoPolicyRepositoryOverrides(),
    ...overrides,
  ];
  await ErrorReporting.initialize(
    config: appConfig,
    appRunner: () => runApp(
      ProviderScope(
        overrides: allOverrides.cast(),
        child: MyApp(launchTitle: appConfig.launchTitle),
      ),
    ),
  );
}

Future<void> init(AppConfig appConfig) async {
  if (appConfig.googleMapsApiKey.isNotEmpty) {
    await NativeBridge.initializeGoogleMaps(appConfig.googleMapsApiKey);
  }
}
