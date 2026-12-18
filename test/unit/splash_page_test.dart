import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openimis_claim_policy_app/core/localization/app_localizations.dart';
import 'package:openimis_claim_policy_app/feature/shared/app_flavour/app_config.dart';
import 'package:openimis_claim_policy_app/feature/splash/splash_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('splash shows name, workflows and progress in French', (
    tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appConfigProvider.overrideWithValue(
            AppConfig(
              launchTitle: 'test',
              environment: AppEnvironment.dev,
              apiBaseUrl: '',
              appApiKey: '',
              onboardingEnabled: false,
            ),
          ),
        ],
        child: const MaterialApp(
          locale: Locale('fr'),
          supportedLocales: [Locale('en'), Locale('fr')],
          localizationsDelegates: [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: SplashPage(),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 1600));

    expect(find.text('openIMIS'), findsOneWidget);
    expect(find.text('Prestations'), findsOneWidget);
    expect(find.text('Polices'), findsOneWidget);
    expect(find.text('Vérification'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Leave before the splash navigates (no router in this test).
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 3));
  });
}
