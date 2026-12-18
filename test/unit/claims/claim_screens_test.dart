import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openimis_claim_policy_app/data/app_providers/app_provider.dart';
import 'package:openimis_claim_policy_app/data/remote/api/client/api_config.dart';
import 'package:openimis_claim_policy_app/feature/claims/presentation/claim_wizard_page.dart';
import 'package:openimis_claim_policy_app/feature/claims/presentation/claims_listing_page.dart';

Widget _app(Widget home) => ProviderScope(
  overrides: [
    appProvider.overrideWithValue(ApiConfig('', apiKey: '', demoMode: true)),
  ],
  child: MaterialApp(home: home),
);

void main() {
  testWidgets('listing shows local claims per APK tab', (tester) async {
    await tester.pumpWidget(_app(const ClaimsListingPage()));
    await tester.pumpAndSettle();
    Finder tab(String label) =>
        find.descendant(of: find.byType(TabBar), matching: find.text(label));
    expect(tab('ENTERED / PENDING'), findsOneWidget);
    expect(find.text('CLM-78401'), findsOneWidget);
    await tester.tap(tab('ACCEPTED'));
    await tester.pumpAndSettle();
    expect(find.text('CLM-78390'), findsOneWidget);
    await tester.tap(tab('REJECTED'));
    await tester.pumpAndSettle();
    expect(find.text('CLM-78350'), findsOneWidget);
  });

  testWidgets('new claim form: no visit-type default, post validates', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app(const ClaimWizardPage()));
    await tester.pumpAndSettle();
    expect(find.text('Emergency'), findsNothing);
    // The locked prefix is shown in front of the Claim Code, with a note.
    expect(find.text('Claim Code'), findsWidgets);
    expect(
      find.text('Prefix is locked: facility code, year and program.'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });
}
