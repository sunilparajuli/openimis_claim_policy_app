import 'package:flutter/services.dart' show appFlavor;
import 'package:flutter/widgets.dart';
import 'package:openimis_claim_policy_app/core/config/env.dart';
import 'package:openimis_claim_policy_app/feature/shared/app_flavour/app_config.dart';
import 'package:openimis_claim_policy_app/feature/shared/app_flavour/shared_main.dart';

const _apiBaseUrl = String.fromEnvironment('API_BASE_URL');
const _dataMode = String.fromEnvironment('DATA_MODE');

/// Server used by the `live` flavor (`--flavor live`) unless
/// `--dart-define=API_BASE_URL=...` says otherwise.
const _liveFlavorBaseUrl = 'https://test-csuapps.minsante.cm/';

void main() {
  WidgetsFlutterBinding.ensureInitialized();

  final isLiveFlavor = appFlavor == 'live';
  // `--dart-define=API_BASE_URL=...` / `DATA_MODE=live|demo` override .env
  // without regenerating it. The `live` flavor defaults to the live Cameroon
  // CSU test server in live mode.
  final apiBaseUrl = _apiBaseUrl.isNotEmpty
      ? _apiBaseUrl
      : isLiveFlavor
      ? _liveFlavorBaseUrl
      : EnvProd.apiBaseUrl;
  final dataMode = _dataMode.isNotEmpty
      ? _dataMode
      : isLiveFlavor
      ? 'live'
      : EnvProd.dataMode;

  final appConfig = AppConfig(
    environment: AppEnvironment.prod,
    apiBaseUrl: apiBaseUrl,
    appApiKey: EnvProd.apiKey,
    dataMode: dataMode.toLowerCase() == 'demo'
        ? AppDataMode.demo
        : AppDataMode.live,
    googleMapsApiKey: EnvProd.googleMapsApiKey,
    onboardingEnabled: EnvProd.onboardingEnabled,
    launchTitle: isLiveFlavor ? 'openIMIS CSU Live' : 'openIMIS',
    initializeCrashlytics: true,
  );
  sharedMain(appConfig);
}
