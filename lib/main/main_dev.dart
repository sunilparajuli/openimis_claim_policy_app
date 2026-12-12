import 'package:flutter/widgets.dart';
import 'package:openimis_claim_policy_app/core/config/env.dart';
import 'package:openimis_claim_policy_app/feature/shared/app_flavour/app_config.dart';
import 'package:openimis_claim_policy_app/feature/shared/app_flavour/shared_main.dart';

const _apiBaseUrl = String.fromEnvironment('API_BASE_URL');
const _dataMode = String.fromEnvironment('DATA_MODE');

void main() {
  WidgetsFlutterBinding.ensureInitialized();

  final appConfig = AppConfig(
    environment: AppEnvironment.dev,
    // `--dart-define=API_BASE_URL=...` / `DATA_MODE=live|demo` override .env
    // without regenerating it, e.g. to point a dev build at the live
    // https://test-csuapps.minsante.cm/ server.
    apiBaseUrl: _apiBaseUrl.isNotEmpty ? _apiBaseUrl : EnvDev.apiBaseUrl,
    appApiKey: EnvDev.apiKey,
    dataMode:
        (_dataMode.isNotEmpty ? _dataMode : EnvDev.dataMode).toLowerCase() ==
            'demo'
        ? AppDataMode.demo
        : AppDataMode.live,
    googleMapsApiKey: EnvDev.googleMapsApiKey,
    onboardingEnabled: EnvDev.onboardingEnabled,
    launchTitle: 'openIMIS Dev',
    initializeCrashlytics: false,
  );
  sharedMain(appConfig);
}
