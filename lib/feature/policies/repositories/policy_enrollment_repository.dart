import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:openimis_claim_policy_app/data/remote/graphql/graphql_service_provider.dart';
import 'package:openimis_claim_policy_app/data/remote/graphql/native_graphql_service.dart';
import 'package:openimis_claim_policy_app/data/remote/json_read.dart';
import 'package:openimis_claim_policy_app/feature/policies/data/remote/policy_dtos.dart';
import 'package:openimis_claim_policy_app/feature/policies/data/remote/policy_queries.dart';
import 'package:openimis_claim_policy_app/feature/policies/models/policy_enrollment.dart';

final policyEnrollmentRepositoryProvider = Provider<PolicyEnrollmentRepository>(
  (ref) => PolicyEnrollmentRepository(ref.watch(graphQLServiceProvider)),
);

class EnrollmentMutationResult {
  const EnrollmentMutationResult({
    required this.clientMutationId,
    this.internalId,
  });

  final String clientMutationId;
  final int? internalId;
}

class MutationLogResult {
  const MutationLogResult({required this.status, this.error});

  /// openIMIS MutationLog: 0 received, 1 error, 2 success.
  final int status;
  final String? error;

  bool get pending => status == 0;
  bool get failed => status == 1;
  bool get succeeded => status == 2;
}

/// The server rejected a mutation (MutationLog status 1). The message carries
/// the `detail` entries of the log, as the APK `CheckMutation` shows them.
class PolicyMutationException implements Exception {
  const PolicyMutationException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// A lookup returned no record (the APK raises `HttpException(404)`).
class PolicyRecordNotFound implements Exception {
  const PolicyRecordNotFound(this.message);
  final String message;

  @override
  String toString() => message;
}

class FamilyServerReference {
  const FamilyServerReference({
    required this.id,
    required this.uuid,
    this.headDateOfBirth,
  });

  final int id;
  final String uuid;

  /// Head insuree date of birth on the server (CSU age checks).
  final DateTime? headDateOfBirth;
}

class PolicyEnrollmentRepository {
  const PolicyEnrollmentRepository(this._graphql);

  final NativeGraphQLService _graphql;

  Future<EnrollmentMutationResult> createFamily(
    PolicyFamilyDraft family, {
    required String clientMutationId,
  }) => _mutate(
    PolicyQueries.createFamily,
    'createFamily',
    PolicyMutationInputs.createFamily(
      family,
      clientMutationId: clientMutationId,
    ),
    clientMutationId,
  );

  Future<EnrollmentMutationResult> createInsuree(
    PolicyInsureeDraft insuree, {
    required int familyId,
    required String clientMutationId,
  }) => _mutate(
    PolicyQueries.createInsuree,
    'createInsuree',
    PolicyMutationInputs.createInsuree(
      insuree,
      familyId: familyId,
      clientMutationId: clientMutationId,
    ),
    clientMutationId,
  );

  Future<EnrollmentMutationResult> updateInsuree(
    PolicyInsureeDraft insuree, {
    required String clientMutationId,
    String? uuid,
    int? familyId,
  }) {
    final target = uuid ?? insuree.uuid;
    if (target == null || target.isEmpty) {
      throw const FormatException('Insuree UUID is required for an update.');
    }
    return _mutate(
      PolicyQueries.updateInsuree,
      'updateInsuree',
      PolicyMutationInputs.updateInsuree(
        insuree,
        uuid: target,
        familyId: familyId ?? insuree.familyId,
        clientMutationId: clientMutationId,
      ),
      clientMutationId,
    );
  }

  Future<EnrollmentMutationResult> createPolicy(
    PolicyDraft policy, {
    required PolicyApplication application,
    required int familyId,
    required String clientMutationId,
  }) => _mutate(
    PolicyQueries.createPolicy,
    'createPolicy',
    PolicyMutationInputs.createPolicy(
      application,
      policy,
      familyId: familyId,
      clientMutationId: clientMutationId,
    ),
    clientMutationId,
  );

  Future<EnrollmentMutationResult> createPremium(
    PolicyPremiumDraft premium, {
    required PolicyApplication application,
    required String policyUuid,
    required String clientMutationId,
  }) => _mutate(
    PolicyQueries.createPremium,
    'createPremium',
    PolicyMutationInputs.createPremium(
      application,
      premium,
      policyUuid: policyUuid,
      clientMutationId: clientMutationId,
    ),
    clientMutationId,
  );

  /// Any beneficiary can be edited (no marker-email restriction).
  Future<PolicyInsureeDraft> insureeForEdit(String chfId) async {
    final data = await _graphql.query(
      PolicyQueries.insureeForEdit,
      variables: {'chfId': chfId},
      options: _mutationOptions,
    );
    final nodes = relayNodes(data['insurees']);
    if (nodes.isEmpty) {
      throw FormatException('No insuree found for MPI $chfId.');
    }
    return InsureeForEditDto.fromJson(
      nodes.first,
    ).toDraft(fallbackChfId: chfId);
  }

  /// APK VIH `FetchInsureeInquire`: the insuree UUID, or
  /// [PolicyRecordNotFound].
  Future<String> insureeUuid(String chfId) async {
    final data = await _graphql.query(
      PolicyQueries.insureeInquire,
      variables: {'chfId': chfId},
      options: _mutationOptions,
    );
    final nodes = relayNodes(data['insurees']);
    final uuid = nodes.isEmpty ? null : jsonString(nodes.first['uuid']);
    if (uuid == null) {
      throw PolicyRecordNotFound("No insuree found with MPI: '$chfId'");
    }
    return uuid;
  }

  Future<MutationLogResult?> mutationStatus(String clientMutationId) async {
    final data = await _graphql.query(
      PolicyQueries.mutationStatus,
      variables: {'clientMutationId': clientMutationId},
      options: _mutationOptions,
    );
    final log = MutationLogDto.fromData(data);
    return log == null
        ? null
        : MutationLogResult(status: log.status, error: log.error);
  }

  /// APK `CheckMutation`: polls every 1.5 s for up to 5 minutes; status 1
  /// throws [PolicyMutationException] with the log details.
  Future<MutationLogResult> waitForMutation(
    String clientMutationId, {
    Duration timeout = const Duration(minutes: 5),
    Duration interval = const Duration(milliseconds: 1500),
    String? message,
  }) async {
    final deadline = DateTime.now().add(timeout);
    while (DateTime.now().isBefore(deadline)) {
      final result = await mutationStatus(clientMutationId);
      if (result != null && !result.pending) {
        if (result.failed) {
          final detail = mutationErrorDetail(result.error);
          throw PolicyMutationException(
            message == null ? detail : '$message:\n$detail',
          );
        }
        return result;
      }
      await Future<void>.delayed(interval);
    }
    throw TimeoutException(
      "Could not retrieve the mutation status of '$clientMutationId' within "
      '${timeout.inMilliseconds}ms',
    );
  }

  /// Resolves the database family ID after createFamily has completed. The
  /// mutation's internalId is the MutationLog ID, not the created family ID.
  Future<int> familyIdForHead(String chfId) async =>
      (await familyForHead(chfId)).id;

  /// APK `FetchFamily` (`GetFamily`); [PolicyRecordNotFound] when the head
  /// has no family on the server.
  Future<FamilyServerReference> familyForHead(String chfId) async {
    final data = await _graphql.query(
      PolicyQueries.familyByHead,
      variables: {'headChfId': chfId},
      options: _mutationOptions,
    );
    final nodes = relayNodes(data['families']);
    if (nodes.isEmpty) {
      throw PolicyRecordNotFound("No beneficiary found with MPI: '$chfId'");
    }
    final family = FamilyRefDto.fromJson(nodes.first);
    final id = family.databaseId;
    if (id == null) {
      throw const FormatException('Family response has no database ID.');
    }
    return FamilyServerReference(
      id: id,
      uuid: family.uuid ?? '',
      headDateOfBirth: family.head?.dob,
    );
  }

  /// APK `FetchPolicy.fetchPolicyUuid` (`GetPolicy`, last policy by enrol
  /// date); [PolicyRecordNotFound] when the family has no policy.
  Future<String> lastPolicyUuid(String familyUuid) async {
    final data = await _graphql.query(
      PolicyQueries.getPolicy,
      variables: {'familyUuid': familyUuid},
      options: _mutationOptions,
    );
    final nodes = relayNodes(data['policiesByFamily']);
    final uuid = nodes.isEmpty
        ? null
        : PolicyRefDto.fromJson(nodes.first).policyUuid;
    if (uuid == null) {
      throw PolicyRecordNotFound(
        "No policy found with family uuid: '$familyUuid'",
      );
    }
    return uuid;
  }

  Future<EnrollmentMutationResult> _mutate(
    String document,
    String field,
    Map<String, dynamic> input,
    String clientMutationId,
  ) async {
    final data = await _graphql.mutate(
      document,
      variables: {'input': input},
      options: _mutationOptions,
    );
    final payload = jsonMap(data[field]);
    if (payload == null) {
      throw FormatException('Missing $field mutation response.');
    }
    final dto = MutationPayloadDto.fromJson(payload);
    return EnrollmentMutationResult(
      clientMutationId: dto.clientMutationId ?? clientMutationId,
      internalId: dto.internalId,
    );
  }

  /// APK `CheckMutation.getErrorDetail`: ` - detail` lines.
  static String mutationErrorDetail(String? raw) {
    if (raw == null || raw.isEmpty) return 'The server rejected the mutation.';
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        final details = decoded
            .whereType<Map>()
            .map((item) => item['detail']?.toString())
            .whereType<String>()
            .where((item) => item.isNotEmpty)
            .map((item) => ' - $item')
            .toList(growable: false);
        if (details.isNotEmpty) return details.join('\n');
      }
    } catch (_) {
      // Some deployments return a translated plain-text error.
    }
    return raw;
  }

  static final _mutationOptions = Options(extra: const {'no_retry': true});
}
