import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:dio/dio.dart';
import 'package:openimis_claim_policy_app/data/remote/api/error/api_error.dart';
import 'package:openimis_claim_policy_app/data/remote/api/providers/http_service_provider.dart';
import 'package:openimis_claim_policy_app/data/remote/api/service/http_service.dart';
import 'package:openimis_claim_policy_app/data/remote/graphql/graphql_service_provider.dart';
import 'package:openimis_claim_policy_app/data/remote/graphql/native_graphql_service.dart';
import 'package:openimis_claim_policy_app/feature/claims/data/remote/claim_dtos.dart';
import 'package:openimis_claim_policy_app/feature/claims/data/remote/claim_queries.dart';
import 'package:openimis_claim_policy_app/feature/claims/models/claim_master_data.dart';
import 'package:openimis_claim_policy_app/feature/claims/models/claim_program.dart';
import 'package:openimis_claim_policy_app/feature/claims/models/claim_service_item_model.dart';
import 'package:openimis_claim_policy_app/feature/claims/models/claim_submission_model.dart';
import 'package:openimis_claim_policy_app/feature/claims/models/diagnosis_model.dart';
import 'package:openimis_claim_policy_app/feature/claims/models/remote_claim.dart';
import 'package:openimis_claim_policy_app/feature/claims/repositories/claim_setup_repository.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'claim_repository.g.dart';

@riverpod
ClaimRepository claimRepository(Ref ref) {
  final http = ref.watch(httpServiceProvider);
  return ClaimRepository(
    http,
    ref.watch(claimMasterDataStoreProvider),
    ref.watch(graphQLServiceProvider),
  );
}

/// Messages of the APK upload (`SynchronizeService.handleUploadClaims`).
/// English keys; the UI translates them with `context.tr`.
abstract final class ClaimUploadMessages {
  static const claimNumberExists = 'Claim number already exists';
  static const noInsureeFound = 'Insuree not found';
  static const invalidChequeNumber = 'Invalid cheque number';
  static const nonUsedChequeNumber = 'Unknown cheque number';
  static const serverError = 'Something went wrong on the server.';
  static const checkConnection = 'Check your internet connection';
}

/// Result of uploading one locally posted claim.
class ClaimUploadOutcome {
  const ClaimUploadOutcome.success() : message = null, detail = null;

  const ClaimUploadOutcome.failure(this.message, [this.detail]);

  /// English message key, `null` on success.
  final String? message;

  /// Server detail (mutation log error), when available.
  final String? detail;

  bool get isSuccess => message == null;
}

/// Mutation-log failure of `createClaim` (APK `CheckMutation` status 1).
class ClaimMutationException implements Exception {
  const ClaimMutationException(this.detail);

  final String detail;

  @override
  String toString() => detail;
}

class ClaimRepository {
  ClaimRepository(
    HttpService http, [
    ClaimMasterDataStore? masterData,
    NativeGraphQLService? graphql,
    this.mutationPollInterval = const Duration(milliseconds: 1500),
    this.mutationTimeout = const Duration(seconds: 600),
  ]) : _masterData = masterData ?? ClaimMasterDataStore(),
       _graphql = graphql ?? NativeGraphQLService(http);

  final ClaimMasterDataStore _masterData;
  final NativeGraphQLService _graphql;

  /// APK `CheckMutation`: 1.5 s delay, 600 s timeout.
  final Duration mutationPollInterval;
  final Duration mutationTimeout;

  static const _noRetry = {'no_retry': true};

  // ---------------------------------------------------------------------------
  // Upload (Synchronize -> Upload claims)
  // ---------------------------------------------------------------------------

  /// Uploads one locally posted claim exactly like the APK:
  /// `ValidateClaimCode` -> `GetInsuree` -> (Chèque Santé: `ChequeImportLine`,
  /// must exist and must not be `New`) -> `CreateClaim` -> `CheckMutation`.
  Future<ClaimUploadOutcome> uploadClaim(ClaimSubmission claim) async {
    try {
      if (!await validateClaimCode(claim.claimCode)) {
        return const ClaimUploadOutcome.failure(
          ClaimUploadMessages.claimNumberExists,
        );
      }
      final insureeId = await findInsureeId(claim.insureeChfId);
      if (insureeId == null) {
        return const ClaimUploadOutcome.failure(
          ClaimUploadMessages.noInsureeFound,
        );
      }
      if (_isChequeSante(claim.program)) {
        final lines = await chequeImportLines(claim.claimPrefix);
        if (lines.isEmpty) {
          return const ClaimUploadOutcome.failure(
            ClaimUploadMessages.invalidChequeNumber,
          );
        }
        if (lines.first.status == 'New') {
          return const ClaimUploadOutcome.failure(
            ClaimUploadMessages.nonUsedChequeNumber,
          );
        }
      }
      await createClaim(claim, insureeId: insureeId);
      return const ClaimUploadOutcome.success();
    } on ClaimMutationException catch (error) {
      return ClaimUploadOutcome.failure(
        ClaimUploadMessages.serverError,
        error.detail,
      );
    } on ApiError catch (error) {
      return ClaimUploadOutcome.failure(
        error.type == ApiErrorType.network || error.type == ApiErrorType.timeout
            ? ClaimUploadMessages.checkConnection
            : ClaimUploadMessages.serverError,
        error.message,
      );
    } on TimeoutException catch (error) {
      return ClaimUploadOutcome.failure(
        ClaimUploadMessages.serverError,
        error.message,
      );
    } on FormatException catch (error) {
      return ClaimUploadOutcome.failure(
        ClaimUploadMessages.serverError,
        error.message,
      );
    }
  }

  /// Submits the claim and waits for its mutation log. Throws on failure.
  Future<bool> submitClaim(ClaimSubmission claim) async {
    final insureeId = await findInsureeId(claim.insureeChfId);
    if (insureeId == null) {
      throw FormatException('No insuree found for MPI ${claim.insureeChfId}.');
    }
    await createClaim(claim, insureeId: insureeId);
    return true;
  }

  /// `ValidateClaimCode`: `true` when the code does not exist yet.
  Future<bool> validateClaimCode(String claimCode) async =>
      validateClaimCodeFromData(
        await _graphql.query(
          ClaimQueries.validateClaimCode,
          variables: {'claimCode': claimCode},
          options: Options(extra: _noRetry),
        ),
      );

  /// `ChequeImportLine` for a Chèque Santé cheque number.
  Future<List<({String code, String status})>> chequeImportLines(
    String chequeNumber,
  ) async => chequeLinesFromData(
    await _graphql.query(
      ClaimQueries.chequeImportLine,
      variables: {'chequeImportLineCode': chequeNumber},
      options: Options(extra: _noRetry),
    ),
  );

  /// `GetInsuree` -> decoded numeric insuree id, `null` when not found.
  Future<int?> findInsureeId(String chfId) async {
    final id = insureeIdFromData(
      await _graphql.query(
        ClaimQueries.insuree,
        variables: {'chfId': chfId},
        options: Options(extra: _noRetry),
      ),
    );
    return id == null ? null : int.tryParse(id);
  }

  /// `CreateClaim` with the fields the APK populates, then `CheckMutation`.
  Future<void> createClaim(
    ClaimSubmission claim, {
    required int insureeId,
  }) async {
    final input = buildCreateClaimInput(
      claim,
      insureeId: insureeId,
      clientMutationId: _uuid(),
    );
    // Like APK `CreateClaimGraphQLRequest`, the input is written inline in
    // the document: the CSU server fails while coercing a `$input` variable
    // ("super(type, obj): obj must be an instance or subtype of type").
    final data = await _graphql.mutate(
      ClaimQueries.createClaimInline(graphQlInputLiteral(input)),
      options: Options(extra: _noRetry),
    );
    if (!data.containsKey('createClaim')) {
      throw const ClaimMutationException('Failed to create claim');
    }
    await _waitForMutation(
      input['clientMutationId'] as String,
      "Error while creating claim '${claim.claimCode}'",
    );
  }

  /// The `CreateClaimMutationInput` the APK sends
  /// (`CreateClaimGraphQLRequest`): decimals and quantities as strings,
  /// package children in `serviceServiceSet` (sub-services) and
  /// `serviceItemSet` (sub-items) exactly as the APK's inline document, PAL
  /// `testNumber` / `tdr`, no `guaranteeId`.
  Map<String, dynamic> buildCreateClaimInput(
    ClaimSubmission claim, {
    required int insureeId,
    required String clientMutationId,
  }) {
    final administrator = _masterData.value?.administrator;
    final program = claim.program;
    return {
      'clientMutationId': clientMutationId,
      'clientMutationLabel': ' create claim ${claim.claimCode}',
      'code': claim.claimCode,
      'insureeId': insureeId,
      'adminId': _requiredId(
        claim.claimAdminId ?? administrator?.id,
        'claim administrator',
      ),
      'dateFrom': _date(claim.startDate),
      'dateTo': _date(claim.endDate),
      'icdId': _requiredId(
        claim.primaryDiagnosis.id ?? _diagnosisId(claim.primaryDiagnosis.code),
        'primary diagnosis',
      ),
      'dateClaimed': _date(claim.claimDate),
      'healthFacilityId': _requiredId(
        claim.healthFacilityId ?? administrator?.healthFacilityId,
        'health facility',
      ),
      'program': _requiredId(program?.id, 'claim program'),
      'visitType': claim.visitType.code,
      'source': 'MOB',
      if (program?.isPal == true) ...{
        'testNumber': claim.testNumber ?? '',
        'tdr': claim.tdr ?? false,
      },
      'services': [
        for (final entry in claim.services)
          {
            'serviceId': _requiredId(
              entry.service.id ?? _serviceId(entry.service.code),
              'service ${entry.service.code}',
            ),
            'priceAsked': '${entry.price}',
            'qtyProvided': '${entry.quantity}',
            'serviceServiceSet': [
              for (final sub in entry.subServices)
                {
                  'subServiceCode': sub.code,
                  'qtyAsked': '${sub.quantity}',
                  'priceAsked': sub.price,
                  'qtyProvided': '${sub.quantity}',
                },
            ],
            'serviceItemSet': [
              for (final sub in entry.subItems)
                {
                  'subItemCode': sub.code,
                  'qtyAsked': '${sub.quantity}',
                  'priceAsked': sub.price,
                  'qtyProvided': '${sub.quantity}',
                },
            ],
            'status': 1,
          },
      ],
      'items': [
        for (final entry in claim.items)
          {
            'itemId': _requiredId(
              entry.item.id ?? _itemId(entry.item.code),
              'item ${entry.item.code}',
            ),
            'priceAsked': '${entry.price}',
            'qtyProvided': '${entry.quantity}',
            'status': 1,
          },
      ],
    };
  }

  Future<void> _waitForMutation(String clientMutationId, String message) async {
    final deadline = DateTime.now().add(mutationTimeout);
    var first = true;
    while (true) {
      if (!first) await Future<void>.delayed(mutationPollInterval);
      first = false;
      final log = mutationLogFromData(
        await _graphql.query(
          ClaimQueries.mutationStatus,
          variables: {'clientMutationId': clientMutationId},
          options: Options(extra: _noRetry),
        ),
      );
      final status = log?.status;
      if (status == 1) {
        throw ClaimMutationException(
          '$message:\n${_mutationErrorDetail(log?.error)}',
        );
      }
      if (status != null && status != 0) return;
      if (!DateTime.now().isBefore(deadline)) {
        throw TimeoutException(
          "Could not retrieve the mutation status of '$clientMutationId' "
          'within ${mutationTimeout.inMilliseconds}ms',
        );
      }
    }
  }

  /// APK `CheckMutation.getErrorDetail`: ` - detail` lines, else raw error.
  static String _mutationErrorDetail(String? error) {
    final raw = error ?? '';
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        final lines = decoded
            .whereType<Map>()
            .map((item) => item['detail']?.toString())
            .whereType<String>()
            .map((detail) => ' - $detail')
            .toList();
        if (lines.isNotEmpty) return lines.join('\n');
      }
    } on FormatException {
      // Some deployments return a translated plain-text error.
    }
    return raw;
  }

  // ---------------------------------------------------------------------------
  // Retrieve (SearchClaimsActivity -> GetClaims)
  // ---------------------------------------------------------------------------

  /// `GetClaims` for the claim administrator with the optional filters of
  /// the APK search screen.
  Future<List<RemoteClaim>> fetchClaims({
    required String claimAdministratorCode,
    RemoteClaimStatus? status,
    DateTime? visitDateFrom,
    DateTime? visitDateTo,
    DateTime? processedDateFrom,
    DateTime? processedDateTo,
  }) async => remoteClaimsFromData(
    await _graphql.query(
      ClaimQueries.claims,
      variables: {
        'claim_administrator_code': claimAdministratorCode,
        'status_claim': status?.code,
        'visit_date_from': _optionalDate(visitDateFrom),
        'visit_date_to': _optionalDate(visitDateTo),
        'processed_date_from': _optionalDate(processedDateFrom),
        'processed_date_to': _optionalDate(processedDateTo),
      },
    ),
  );

  // ---------------------------------------------------------------------------
  // Local master data
  // ---------------------------------------------------------------------------

  ClaimMasterData? get masterData => _masterData.value;

  /// Master list of diagnoses (ICD-10).
  List<Diagnosis> getDiagnoses() => _masterData.value?.diagnoses ?? const [];

  /// Master list of medical services.
  List<MedicalService> getAvailableServices() =>
      _masterData.value?.services ?? const [];

  /// Master list of medications and pharmaceuticals.
  List<MedicationItem> getAvailableItems() =>
      _masterData.value?.items ?? const [];

  List<ClaimProgram> getPrograms() => _masterData.value?.programs ?? const [];

  /// Programmes offered in the claim form (facility ∩ administrator).
  List<ClaimProgram> getEligiblePrograms() =>
      _masterData.value?.eligiblePrograms ?? const [];

  /// `GetControls` adjustability, `M` when unknown.
  String adjustability(String fieldName) =>
      _masterData.value?.adjustability(fieldName) ?? 'M';

  /// APK `filterItemsServices`: services of the selected programme only.
  List<MedicalService> servicesForProgram(ClaimProgram program) =>
      getAvailableServices()
          .where(
            (service) => _matchesProgram(
              service.programId,
              service.programCode,
              program,
            ),
          )
          .toList(growable: false);

  /// APK `filterItemsServices`: items of the selected programme only.
  List<MedicationItem> itemsForProgram(ClaimProgram program) =>
      getAvailableItems()
          .where(
            (item) =>
                _matchesProgram(item.programId, item.programCode, program),
          )
          .toList(growable: false);

  static bool _matchesProgram(
    String? programId,
    String? programCode,
    ClaimProgram program,
  ) => programId != null
      ? programId == program.id
      : programCode != null && programCode == program.code;

  Diagnosis? diagnosisByCode(String code) =>
      getDiagnoses().where((value) => value.code == code).firstOrNull;

  /// APK `getDiseaseCode`: restored claims carry diagnosis names.
  Diagnosis? diagnosisByName(String name) =>
      getDiagnoses().where((value) => value.name == name).firstOrNull;

  ClaimProgram? programByName(String name) =>
      getPrograms().where((value) => value.name == name).firstOrNull;

  MedicalService? serviceByCode(String code) =>
      getAvailableServices().where((value) => value.code == code).firstOrNull;

  MedicationItem? itemByCode(String code) =>
      getAvailableItems().where((value) => value.code == code).firstOrNull;

  bool containsDiagnosis(Diagnosis diagnosis) => getDiagnoses().any(
    (candidate) =>
        candidate.code == diagnosis.code &&
        (diagnosis.id == null || candidate.id == diagnosis.id),
  );

  bool containsProgram(ClaimProgram program) => getPrograms().any(
    (candidate) =>
        candidate.code == program.code &&
        (program.id == null || candidate.id == program.id),
  );

  String? _diagnosisId(String code) => diagnosisByCode(code)?.id;
  String? _serviceId(String code) => serviceByCode(code)?.id;
  String? _itemId(String code) => itemByCode(code)?.id;

  bool _isChequeSante(ClaimProgram? program) => program?.isChequeSante == true;

  static int _requiredId(String? value, String label) {
    final id = int.tryParse(decodeRelayId(value) ?? '');
    if (id == null) throw FormatException('Missing server ID for $label.');
    return id;
  }

  static String _date(DateTime value) =>
      value.toIso8601String().substring(0, 10);

  static String? _optionalDate(DateTime? value) =>
      value == null ? null : _date(value);

  /// APK `UUID.randomUUID()` (version 4) client mutation id.
  static String _uuid() {
    final random = Random.secure();
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
        '${hex.substring(12, 16)}-${hex.substring(16, 20)}-'
        '${hex.substring(20)}';
  }
}

/// GraphQL input literal for [value] (APK builds the same text by hand):
/// strings quoted and escaped, numbers and booleans bare, lists and objects
/// recursively. Null fields are omitted.
String graphQlInputLiteral(Object? value) => switch (value) {
  null => 'null',
  String() => jsonEncode(value),
  num() || bool() => '$value',
  Map() =>
    '{${[for (final entry in value.entries)
      if (entry.value != null) '${entry.key}: ${graphQlInputLiteral(entry.value)}'].join(' ')}}',
  Iterable() => '[${value.map(graphQlInputLiteral).join(' ')}]',
  _ => jsonEncode(value.toString()),
};
