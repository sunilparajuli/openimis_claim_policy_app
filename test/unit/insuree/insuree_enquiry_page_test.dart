import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openimis_claim_policy_app/core/localization/app_localizations.dart';
import 'package:openimis_claim_policy_app/feature/insuree/data/local/insuree_enquiry_cache.dart';
import 'package:openimis_claim_policy_app/feature/insuree/models/insuree_model.dart';
import 'package:openimis_claim_policy_app/feature/insuree/presentation/insuree_enquiry_page.dart';
import 'package:openimis_claim_policy_app/feature/insuree/repositories/insuree_enquiry_service.dart';

import 'insuree_enquiry_service_test.dart';

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  Widget app(FakeInsureeRepository repository) => ProviderScope(
    overrides: [
      insureeEnquiryServiceProvider.overrideWithValue(
        InsureeEnquiryService(repository, InsureeEnquiryCache.memory()),
      ),
      enquiryHiddenFieldsProvider.overrideWithValue(const {}),
    ],
    child: const MaterialApp(
      locale: Locale('en'),
      supportedLocales: [Locale('en'), Locale('fr')],
      localizationsDelegates: [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: InsureeEnquiryPage(),
    ),
  );

  testWidgets('shows identity, coverage, deductions and balances', (
    tester,
  ) async {
    final repository = FakeInsureeRepository()
      ..insuree = const Insuree(
        chfId: '123456789',
        fullName: 'DOE Jane',
        dob: '1985-02-01',
        gender: 'Female',
        policies: [policy],
      );
    await tester.pumpWidget(app(repository));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(EditableText), ' 123456789 ');
    await tester.tap(find.text('Verify'));
    await tester.pumpAndSettle();

    expect(find.textContaining('DOE Jane', findRichText: true), findsOneWidget);
    expect(find.text('Policy Status: Covered'), findsOneWidget);
    expect(find.text('CSU01'), findsOneWidget);
    expect(find.text('Deduction: IP: 0'), findsOneWidget);
    expect(find.text('Ceiling: IP: 300000 OP: 150000'), findsOneWidget);
    expect(find.text('Total visits left: 3'), findsOneWidget);
    expect(find.text('Consultation amount left: 2500.5'), findsOneWidget);
  });

  testWidgets('unknown number shows the APK message', (tester) async {
    await tester.pumpWidget(app(FakeInsureeRepository()));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(EditableText), '000');
    await tester.tap(find.text('Verify'));
    await tester.pumpAndSettle();
    expect(
      find.text('Member with this Insuree number does not exist.'),
      findsOneWidget,
    );
  });
}
