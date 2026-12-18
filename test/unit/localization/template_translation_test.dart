import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openimis_claim_policy_app/core/localization/app_localizations.dart';
import 'package:openimis_claim_policy_app/data/remote/api/error/api_error.dart';

void main() {
  final french = AppLocalizations(const Locale('fr'));
  final english = AppLocalizations(const Locale('en'));

  test('messages built with values are translated through templates', () {
    expect(
      french.translate("Error while creating policy for beneficiary '123'"),
      "Erreur lors de la création de la police du bénéficiaire '123'",
    );
    expect(
      french.translate('No insuree found for MPI 99.'),
      'Aucun assuré trouvé pour le MPI 99.',
    );
    expect(
      french.translate('Upload complete: 3 selected claim(s) uploaded.'),
      'Envoi terminé : 3 prestation(s) sélectionnée(s) envoyée(s).',
    );
    expect(french.translate('Sec Dg 2'), 'Diag. sec. 2');
  });

  test('exact keys win and unknown text stays as is', () {
    expect(french.translate('Uploading…'), 'Envoi en cours…');
    expect(french.translate('Not a known sentence'), 'Not a known sentence');
    expect(english.translate('Uploading…'), 'Uploading…');
  });

  test('an API error reads as its user message, which is translated', () {
    const error = ApiError(type: ApiErrorType.network, message: 'offline');
    expect('$error', 'No internet connection. Please check your network.');
    expect(french.translate('$error'), isNot('$error'));
  });
}
