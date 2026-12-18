import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:openimis_claim_policy_app/data/remote/api/api_endpoints.dart';
import 'package:openimis_claim_policy_app/data/remote/api/error/api_error.dart';
import 'package:openimis_claim_policy_app/data/remote/api/providers/http_service_provider.dart';
import 'package:openimis_claim_policy_app/data/remote/api/service/http_service.dart';
import 'package:openimis_claim_policy_app/data/remote/graphql/graphql_service_provider.dart';
import 'package:openimis_claim_policy_app/data/remote/graphql/native_graphql_service.dart';
import 'package:openimis_claim_policy_app/data/remote/json_read.dart';
import 'package:openimis_claim_policy_app/feature/policies/data/remote/policy_dtos.dart';
import 'package:openimis_claim_policy_app/feature/policies/data/remote/policy_queries.dart';
import 'package:openimis_claim_policy_app/feature/policies/models/policy_renewal.dart';
import 'package:openimis_claim_policy_app/feature/policies/repositories/policy_enrollment_repository.dart';

final policyRenewalRepositoryProvider = Provider<PolicyRenewalRepository>(
  (ref) => PolicyRenewalRepository(
    ref.watch(graphQLServiceProvider),
    ref.watch(httpServiceProvider),
  ),
);

/// The server has no renewal API: the Cameroon policy module (`mngoe/
/// openimis-be-policy_py` `test-csu` / `main-csu`) exposes neither
/// `policyRenewals` nor `deletePolicyRenewals`, so `GetRenewals` fails there
/// with "Cannot query field". The Policies APKs fail the same way.
class PolicyRenewalsUnavailable implements Exception {
  const PolicyRenewalsUnavailable();

  static const message =
      'This server does not provide policy renewals. Renewals cannot be listed or sent.';

  @override
  String toString() => message;
}

/// Result of the APK renewal receipt check.
enum ReceiptCheck {
  /// `200 true`, any other status, or no answer (offline): accepted.
  accepted,

  /// `200 false`: "This receipt number is already used."
  alreadyUsed,

  /// `401`: "Please login first, to check receipt number."
  loginRequired,
}

/// Renewal contract of the Policies APKs: renewals are listed with
/// `GetRenewals` and both "upload" and "discontinue" only send
/// `deletePolicyRenewals(uuids)`; `RenewPolicy` is never called.
class PolicyRenewalRepository {
  const PolicyRenewalRepository(this._graphql, this._http);

  final NativeGraphQLService _graphql;
  final HttpService _http;

  /// APK `FetchPolicyRenewals`.
  Future<List<PolicyRenewal>> fetchRenewals() async {
    final data = await _withRenewalApi(
      () => _graphql.query(PolicyQueries.getRenewals),
    );
    return relayNodes(data['policyRenewals'])
        .map(PolicyRenewalDto.fromJson)
        .whereType<PolicyRenewal>()
        .toList(growable: false);
  }

  /// APK `DeletePolicyRenewalGraphQLRequest.delete(uuid)`.
  Future<void> deleteRenewal(String uuid) async {
    final data = await _withRenewalApi(
      () => _graphql.mutate(
        PolicyQueries.deleteRenewal,
        variables: {'input': PolicyMutationInputs.deleteRenewal(uuid)},
        options: Options(extra: const {'no_retry': true}),
      ),
    );
    if (jsonMap(data['deletePolicyRenewals']) == null) {
      throw const FormatException('Missing deletePolicyRenewals response.');
    }
  }

  /// APK `DeletePolicyRenewal.execute(int id)`: finds the renewal by ID in
  /// `GetRenewals`, then deletes it by UUID.
  Future<void> deleteRenewalById(int id) async {
    final renewal = (await fetchRenewals())
        .where((item) => item.id == id)
        .firstOrNull;
    if (renewal == null) {
      throw PolicyRecordNotFound("Renewal with id '$id' doesn't exists");
    }
    await deleteRenewal(renewal.uuid);
  }

  /// Turns the GraphQL "Cannot query field" schema error for the renewal
  /// fields into [PolicyRenewalsUnavailable].
  static Future<T> _withRenewalApi<T>(Future<T> Function() call) async {
    try {
      return await call();
    } on ApiError catch (error) {
      if (isMissingRenewalApi(error)) throw const PolicyRenewalsUnavailable();
      rethrow;
    }
  }

  static bool isMissingRenewalApi(ApiError error) {
    final message = error.message;
    return message.contains('Cannot query field') &&
        (message.contains('"policyRenewals"') ||
            message.contains('"deletePolicyRenewals"'));
  }

  /// APK `Renewal.isValidate` receipt check
  /// (`POST rest/api/premium/receipt {ReceiptNo, CHFID}`).
  Future<ReceiptCheck> checkReceipt({
    required String receiptNo,
    required String chfId,
  }) async {
    try {
      final response = await _http.post<dynamic>(
        ApiEndpoints.premiumReceipt,
        options: Options(
          headers: {'api-version': ApiEndpoints.commissionsApiVersion},
          extra: const {'no_retry': true},
        ),
        data: {'ReceiptNo': receiptNo, 'CHFID': chfId},
      );
      if (response.statusCode == 200) {
        final unique = response.data.toString().trim().toLowerCase() == 'true';
        return unique ? ReceiptCheck.accepted : ReceiptCheck.alreadyUsed;
      }
      if (response.statusCode == 401) return ReceiptCheck.loginRequired;
      return ReceiptCheck.accepted;
    } on ApiError catch (error) {
      if (error.statusCode == 401 || error.type == ApiErrorType.unauthorized) {
        return ReceiptCheck.loginRequired;
      }
      return ReceiptCheck.accepted;
    } on DioException catch (error) {
      if (error.response?.statusCode == 401) return ReceiptCheck.loginRequired;
      return ReceiptCheck.accepted;
    }
  }
}
