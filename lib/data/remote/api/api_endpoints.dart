/// Every server path the app calls, relative to `ApiConfig.baseUrl`.
///
/// When the backend moves or versions an endpoint, change it here only.
/// GraphQL documents live next to their feature in `*_queries.dart` files.
abstract final class ApiEndpoints {
  /// openIMIS GraphQL gateway used by policies, insurees, claims and reports.
  static const graphql = 'api/graphql';

  /// FHIR R4 login returning `{token, exp}`.
  static const login = 'api/api_fhir_r4/login/';

  /// FHIR R4 practitioner lookup (claim administrator profile).
  static const practitioner = 'api/api_fhir_r4/Practitioner/';

  /// Zipped CSU master data extract.
  static const masterData = 'api/tools/extracts/download_master_data';

  /// Legacy REST commission report used by the Policies Android app.
  static const commissions = 'rest/api/policy/commissions';
  static const commissionsApiVersion = '3';

  /// Legacy REST receipt check of the Policies APK renewal form
  /// (`POST {ReceiptNo, CHFID}` -> `true` when the receipt is unused).
  /// Same `api-version` header as [commissions].
  static const premiumReceipt = 'rest/api/premium/receipt';

  /// Insuree photo file (`GetPhotoBytesRequest` of the Policies APKs):
  /// `GET Images/Updated/{file name}`; [file] may be a `folder/name` path.
  static String insureePhoto(String file) =>
      'Images/Updated/${Uri.encodeComponent(file.split(RegExp(r'[\\/]')).last)}';

  /// Token refresh. The openIMIS FHIR login issues no refresh token, so this
  /// is only reached when a deployment adds one.
  static const refreshToken = '/auth/refresh';
}
