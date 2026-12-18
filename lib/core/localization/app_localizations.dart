import 'package:flutter/widgets.dart';
import 'ui_translations.dart';

/// Provides bilingual localized strings (English and French) for the openIMIS app.
///
/// Default language is English ('en').
class AppLocalizations {
  final Locale locale;

  AppLocalizations(this.locale);

  static AppLocalizations of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations) ??
        AppLocalizations(const Locale('en'));
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  bool get isFrench => locale.languageCode == 'fr';

  String translate(String english) {
    if (!isFrench) return english;
    return frenchUiTranslations[english] ??
        _translateTemplate(english) ??
        english;
  }

  /// Keys with `{name}` placeholders match messages built with values, e.g.
  /// 'No insuree found for MPI {chfId}.' matches 'No insuree found for MPI
  /// 123.' and the value is copied into the French text.
  static String? _translateTemplate(String english) {
    for (final template in _templates) {
      final match = template.pattern.firstMatch(english);
      if (match == null) continue;
      var french = template.french;
      for (var i = 0; i < template.names.length; i++) {
        french = french.replaceAll(
          '{${template.names[i]}}',
          match.group(i + 1) ?? '',
        );
      }
      return french;
    }
    return null;
  }

  static final List<({RegExp pattern, List<String> names, String french})>
  _templates = [
    for (final entry in frenchUiTranslations.entries)
      if (entry.key.contains('{'))
        () {
          final names = <String>[];
          final pattern = entry.key.splitMapJoin(
            RegExp(r'\{([A-Za-z]+)\}'),
            onMatch: (match) {
              names.add(match.group(1)!);
              return '(.+?)';
            },
            onNonMatch: RegExp.escape,
          );
          return (
            pattern: RegExp('^$pattern\$', dotAll: true),
            names: names,
            french: entry.value,
          );
        }(),
  ];

  // Common
  String get appTitle => isFrench ? 'openIMIS Santé' : 'openIMIS Healthcare';
  String get welcomeBack => isFrench ? 'Bienvenue !' : 'Welcome Back!';
  String get welcomeSubtitle => isFrench
      ? 'Couverture Santé Universelle • Prestations & Polices'
      : 'Universal Health Coverage • Claims & Policies';
  String get submit => isFrench ? 'Soumettre' : 'Submit';
  String get cancel => isFrench ? 'Annuler' : 'Cancel';
  String get back => isFrench ? 'Retour' : 'Back';
  String get continueBtn => isFrench ? 'Continuer' : 'Continue';
  String get done => isFrench ? 'Terminé' : 'Done';
  String get search => isFrench ? 'Rechercher' : 'Search';
  String get verify => isFrench ? 'Vérifier' : 'Verify';
  String get language => isFrench ? 'Langue' : 'Language';
  String get english => 'English';
  String get french => 'Français';

  // Insuree Verification
  String get insureeVerificationTitle => isFrench
      ? 'Vérification Assuré & Police'
      : 'Insuree Verification & Policy';
  String get searchInsureeTitle =>
      isFrench ? 'Rechercher un assuré par numéro' : 'Search Insurance No';
  String get chfIdLabel => isFrench ? 'Numéro d’assurance' : 'Insurance No';
  String get simulateQrScan =>
      isFrench ? 'Scanner Code QR' : 'Simulate QR Scan';
  String get policyStatus => isFrench ? 'Statut de la Police' : 'Policy Status';
  String get active => isFrench ? 'ACTIF' : 'ACTIVE';
  String get expired => isFrench ? 'EXPIRÉ' : 'EXPIRED';
  String get suspended => isFrench ? 'SUSPENDU' : 'SUSPENDED';
  String get validUntil => isFrench ? 'Valide jusqu\'au :' : 'Valid Until:';
  String get benefitBalances => isFrench
      ? 'Plafonds de prestations & Soldes'
      : 'Benefit Balances & Limits';
  String get opCeiling => isFrench ? 'Plafond Ambulatoire (OP)' : 'OP Ceiling';
  String get ipCeiling =>
      isFrench ? 'Plafond Hospitalisation (IP)' : 'IP Ceiling';
  String get visitsLeft => isFrench ? 'Visites Restantes' : 'Visits Left';
  String get consultationsLeft =>
      isFrench ? 'Consultations Restantes' : 'Consultations';
  String get startClaimForInsuree => isFrench
      ? 'Créer une Réclamation pour cet Assuré'
      : 'Start New Claim for this Insuree';

  // Claim Wizard
  String get newClaimFormTitle =>
      isFrench ? 'Formulaire de Réclamation (FHIR)' : 'New Claim Form';
  String get visitAndFacility =>
      isFrench ? 'Détails de la réclamation' : 'Claim Details';
  String get healthFacility =>
      isFrench ? 'Code de la formation sanitaire' : 'Health Facility Code';
  String get claimCode => isFrench ? 'Code de la réclamation' : 'Claim Code';
  String get claimAdminDoctor =>
      isFrench ? 'Administrateur de prestations' : 'Claim Admin';
  String get visitType => isFrench ? 'Type de Visite' : 'Visit Type';
  String get visitEmergency => isFrench ? 'Urgence' : 'Emergency';
  String get visitReferral => isFrench ? 'Référé' : 'Referral';
  String get visitOther => isFrench ? 'Autre' : 'Other';
  String get guaranteeNumber =>
      isFrench ? 'Numéro de garantie' : 'Guarantee No';
  String get diagnoses => isFrench ? 'Diagnostic' : 'Diagnosis';
  String get primaryDiagnosis => isFrench ? 'Diagnostic' : 'Diagnosis';
  String get secondaryDiagnoses =>
      isFrench ? 'Diagnostics supplémentaires' : 'Additional Diagnoses';
  String get addSecondaryDiagnosis =>
      isFrench ? 'Ajouter un diagnostic' : 'Add Diagnosis';
  String get medicalServices => isFrench ? 'Prestations' : 'Services';
  String get addMedicalService =>
      isFrench ? 'Ajouter des prestations' : 'Add Services';
  String get medicationsAndItems => isFrench ? 'Articles' : 'Items';
  String get addMedication => isFrench ? 'Ajouter des articles' : 'Add Items';
  String get reviewAndAdjudication => isFrench ? 'Révision' : 'Review';
  String get totalClaimAmount =>
      isFrench ? 'Montant Total Réclamé' : 'Total Claim Amount';
  String get submitFhirClaim =>
      isFrench ? 'Enregistrer la réclamation' : 'Post Claim';

  // Policy Renewal
  String get policyRenewalTitle =>
      isFrench ? 'Renouvellement de Police' : 'Policy Renewal Form';
  String get insureeIdentification => isFrench
      ? 'Identification de l\'Assuré'
      : 'Insuree & Policy Identification';
  String get insurancePlan =>
      isFrench ? 'Régime d\'Assurance Maladie' : 'Health Insurance Plan';
  String get paymentDetails =>
      isFrench ? 'Paiement & Quittance' : 'Payment & Receipt Details';
  String get payerType => isFrench ? 'Type de Payeur' : 'Payer Type';
  String get payerSelf =>
      isFrench ? 'Assuré / Ménage' : 'Self (Individual / Household)';
  String get payerGov =>
      isFrench ? 'Subvention Publique' : 'Government Subsidy';
  String get payerDonor => isFrench ? 'Donateur / ONG' : 'Donor / NGO Grant';
  String get receiptNumber => isFrench
      ? 'Numéro de Reçu Bancaire / Mobile Money'
      : 'Bank / Mobile Money Receipt Number';
  String get calculatedPremium =>
      isFrench ? 'Prime Calculée :' : 'Calculated Premium:';
  String get confirmRenewal => isFrench
      ? 'Confirmer le Renouvellement'
      : 'Confirm & Submit Policy Renewal';
}

extension LocalizedUi on BuildContext {
  String tr(String english) => AppLocalizations.of(this).translate(english);

  /// Translates a message that may come from an exception or be several
  /// lines long: drops Dart exception prefixes, then translates the whole
  /// text or, failing that, each line.
  String trMessage(String message) {
    var text = message.trim();
    for (final prefix in const [
      'FormatException: ',
      'Exception: ',
      'Bad state: ',
    ]) {
      if (text.startsWith(prefix)) text = text.substring(prefix.length);
    }
    final whole = tr(text);
    if (whole != text || !text.contains('\n')) return whole;
    return text.split('\n').map(tr).join('\n');
  }

  /// Translates [english] (a template with `{name}` placeholders), then fills
  /// in [args]: `trArgs('{count} pending', {'count': 3})`.
  String trArgs(String english, Map<String, Object?> args) {
    var text = tr(english);
    args.forEach((name, value) => text = text.replaceAll('{$name}', '$value'));
    return text;
  }
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  bool isSupported(Locale locale) => ['en', 'fr'].contains(locale.languageCode);

  @override
  Future<AppLocalizations> load(Locale locale) {
    return Future.value(AppLocalizations(locale));
  }

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}
