import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:openimis_claim_policy_app/data/remote/api/error/api_error.dart';
import 'package:openimis_claim_policy_app/data/remote/api/providers/http_service_provider.dart';
import 'package:openimis_claim_policy_app/data/remote/api/service/http_service.dart';
import 'package:openimis_claim_policy_app/data/remote/graphql/graphql_service_provider.dart';
import 'package:openimis_claim_policy_app/data/remote/graphql/native_graphql_service.dart';
import 'package:openimis_claim_policy_app/feature/claims/data/local/claim_master_data_cache.dart';
import 'package:openimis_claim_policy_app/feature/claims/data/remote/claim_dtos.dart';
import 'package:openimis_claim_policy_app/feature/claims/data/remote/claim_queries.dart';
import 'package:openimis_claim_policy_app/feature/claims/models/claim_master_data.dart';
import 'package:openimis_claim_policy_app/feature/claims/models/claim_service_item_model.dart';

final claimMasterDataStoreProvider = Provider<ClaimMasterDataStore>(
  (ref) => ClaimMasterDataStore(),
);

final claimSetupRepositoryProvider = Provider<ClaimSetupRepository>((ref) {
  return ClaimSetupRepository(
    ref.watch(httpServiceProvider),
    ref.watch(graphQLServiceProvider),
    ref.watch(claimMasterDataStoreProvider),
    const ClaimMasterDataCache(),
  );
});

/// Downloads the Claims master data in the order of the APK start-up
/// (`MainActivity`): `GetControls` -> `GetClaimAdmins` -> code validation ->
/// `GetDiagnosis` -> `GetPrograms` -> `GetHealthFacility` -> `GetServices` +
/// `GetPaymentList` -> `GetMedications`. Every paged query is read to the end.
class ClaimSetupRepository {
  /// [http] is unused since the FHIR Practitioner lookup was replaced by
  /// `GetClaimAdmins`; it is kept so existing call sites stay valid.
  ClaimSetupRepository(
    HttpService http,
    this._graphql,
    this._store, [
    this._cache = const ClaimMasterDataCache(),
  ]);

  final NativeGraphQLService _graphql;
  final ClaimMasterDataStore _store;
  final ClaimMasterDataCache _cache;

  /// Sets up Claims for [claimAdministratorCode]. The catalogue saved by an
  /// earlier synchronization for the same code is used as-is unless
  /// [refresh] is true (manual "Download master data").
  Future<ClaimMasterData> initialize(
    String claimAdministratorCode, {
    void Function(String message)? onProgress,
    bool refresh = false,
  }) async {
    final code = claimAdministratorCode.trim();
    if (code.isEmpty) {
      throw const FormatException('Please enter Claim Admin Code.');
    }
    if (!refresh) {
      final saved = await restoreSaved(code);
      if (saved != null) return saved;
    }

    try {
      return await _synchronize(code, onProgress: onProgress);
    } catch (error) {
      if (error is FormatException ||
          error is ApiError &&
              const {
                ApiErrorType.client,
                ApiErrorType.unauthorized,
                ApiErrorType.forbidden,
                ApiErrorType.notFound,
              }.contains(error.type)) {
        rethrow;
      }
      onProgress?.call('Loading offline claim catalogue…');
      final cached = await _cache.load(code);
      if (cached == null) rethrow;
      _store.value = cached;
      return cached;
    }
  }

  /// Loads the catalogue saved by the last synchronization for [code] into
  /// memory (APK: master data lives in SQLite until the user refreshes it).
  /// Returns null when nothing usable is saved.
  Future<ClaimMasterData?> restoreSaved(String code) async {
    final saved = await _cache.load(code);
    if (saved == null || !saved.isComplete) return null;
    _store.value = saved;
    return saved;
  }

  Future<ClaimMasterData> _synchronize(
    String code, {
    void Function(String message)? onProgress,
  }) async {
    onProgress?.call('Validating Claim Administrator…');
    final controls = controlsFromData(
      await _graphql.query(ClaimQueries.controls),
    );
    final administrators = await _readAll(
      ClaimQueries.claimAdmins,
      claimAdminsFromData,
    );
    // APK SQLHandler.getClaimAdminInfo: `upper(Code) like '<INPUT>'`, so the
    // code is matched case-insensitively ("tinker" finds "TINKER").
    final upperCode = code.toUpperCase();
    final administrator = administrators
        .where((admin) => admin.code.toUpperCase() == upperCode)
        .firstOrNull;
    if (administrator == null) {
      throw const FormatException('Invalid Claim Admin Code.');
    }

    onProgress?.call('Checking for updates');
    final diagnoses = await _readAll(ClaimQueries.diagnoses, diagnosesFromData);
    if (diagnoses.isEmpty) {
      throw const FormatException('No diagnoses returned by openIMIS.');
    }

    onProgress?.call('Programs…');
    final programs = programsFromData(
      await _graphql.query(
        ClaimQueries.programs,
        variables: {'first': ClaimQueries.programsFirst},
      ),
    );
    final facilities = await _readAll(
      ClaimQueries.healthFacilities,
      healthFacilitiesFromData,
    );
    final facilityPrograms = facilities
        .where((facility) => facility.key == administrator.healthFacilityId)
        .firstOrNull
        ?.value;

    onProgress?.call('Diagnoses, Services, Items…');
    final rawServices = await _readAll(
      ClaimQueries.services,
      servicesFromData,
      variables: {'hfId': administrator.healthFacilityId},
    );
    if (rawServices.isEmpty) {
      throw const FormatException('Services and items mapping is incomplete.');
    }
    final paymentList = paymentListFromData(
      // Use the server's spelling of the code in case the filter is exact.
      await _graphql.query(
        ClaimQueries.paymentList,
        variables: {'code': administrator.code},
      ),
    );
    if (paymentList == null) {
      throw const FormatException(
        'No price list found for Claim Administrator.',
      );
    }
    final services = [
      for (final service in rawServices)
        _withPrice(service, paymentList.servicePrices[service.code]),
    ];
    final items = await _readAll(ClaimQueries.medications, medicationsFromData);
    if (items.isEmpty) {
      throw const FormatException('Services and items mapping is incomplete.');
    }

    final result = ClaimMasterData(
      administrator: ClaimAdministratorProfile(
        id: administrator.id,
        code: administrator.code,
        displayName: administrator.displayName,
        healthFacilityCode: administrator.healthFacilityCode.isNotEmpty
            ? administrator.healthFacilityCode
            : paymentList.healthFacilityCode,
        healthFacilityName: paymentList.healthFacilityName,
        healthFacilityId: administrator.healthFacilityId,
        programIds: administrator.programIds,
      ),
      diagnoses: diagnoses,
      services: services,
      items: items,
      programs: programs,
      healthFacilityProgramIds: facilityPrograms,
      controls: controls,
    );
    _store.value = result;
    await _cache.save(result);
    return result;
  }

  /// Reads a connection paged with `offset` (+100) until `hasNextPage` is
  /// false, like the APK `Fetch*` use cases.
  Future<List<T>> _readAll<T>(
    String document,
    ClaimPage<T> Function(Map<String, dynamic> data) parse, {
    Map<String, dynamic> variables = const {},
  }) async {
    final result = <T>[];
    var offset = 0;
    while (true) {
      final page = parse(
        await _graphql.query(
          document,
          variables: {...variables, 'offset': offset},
        ),
      );
      result.addAll(page.nodes);
      if (!page.hasNextPage || page.nodes.isEmpty) return result;
      offset += ClaimQueries.pageStep;
    }
  }

  /// The APK stores the facility price-list price when the service code is
  /// in the price list, otherwise the service's own price.
  static MedicalService _withPrice(MedicalService service, double? price) =>
      price == null
      ? service
      : MedicalService(
          id: service.id,
          code: service.code,
          name: service.name,
          price: price,
          category: service.category,
          programCode: service.programCode,
          programId: service.programId,
          packageType: service.packageType,
          subServices: service.subServices,
          subItems: service.subItems,
        );
}
