import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:openimis_claim_policy_app/data/remote/api/error/api_error.dart';
import 'package:openimis_claim_policy_app/feature/policies/data/offline/policy_enrollment_database.dart';
import 'package:openimis_claim_policy_app/feature/policies/models/offline_insuree_update.dart';
import 'package:openimis_claim_policy_app/feature/policies/models/offline_policy_enrollment.dart';
import 'package:openimis_claim_policy_app/feature/policies/models/policy_enrollment.dart';
import 'package:openimis_claim_policy_app/feature/policies/models/policy_master_data.dart';
import 'package:openimis_claim_policy_app/feature/policies/models/policy_product.dart';
import 'package:openimis_claim_policy_app/feature/policies/models/policy_renewal.dart';
import 'package:openimis_claim_policy_app/feature/policies/repositories/policy_enrollment_repository.dart';
import 'package:openimis_claim_policy_app/feature/policies/repositories/policy_renewal_repository.dart';
import 'package:openimis_claim_policy_app/feature/shared/providers/csu_master_data_provider.dart';

final offlinePolicyEnrollmentRepositoryProvider =
    Provider<OfflinePolicyEnrollmentRepository>(
      (ref) => OfflinePolicyEnrollmentRepository(
        PolicyEnrollmentDatabase.instance,
        ref.watch(policyEnrollmentRepositoryProvider),
        ref.watch(policyRenewalRepositoryProvider),
        masterData: () {
          final snapshot = ref.read(csuMasterDataProvider).value;
          return snapshot == null ? null : PolicyMasterData(snapshot.data);
        },
      ),
    );

/// APK upload messages (English keys of `ui_translations.dart`).
abstract final class PolicySyncMessages {
  static const recordNotFound =
      'Member with this Insuree number does not exist.';
  static const minAge =
      "The Beneficiary don't have a minimal required age for this policy";
  static const maxAge =
      'The Beneficiary exceeded the maximal required age for this policy';
  static const serverError =
      'Something went wrong on the server. Failed to upload data.';
  static const interrupted =
      'Process has been interrupted. Please check your internet connection.';
  static const withoutPolicy = 'without a policy';
  static const withoutPremium = 'without a premium';
  static const renewalAccepted = 'Renewal accepted';
}

/// One line of the synchronization report (`[CHFID] message`).
class PolicySyncMessage {
  const PolicySyncMessage(this.chfId, this.message, {this.detail});

  final String chfId;

  /// English key, translated by the screen.
  final String message;
  final String? detail;

  @override
  String toString() => '[$chfId] $message${detail == null ? '' : '\n$detail'}';
}

class PolicyEnrollmentSyncResult {
  const PolicyEnrollmentSyncResult({
    required this.synced,
    required this.failed,
    this.messages = const [],
  });

  final int synced;
  final int failed;
  final List<PolicySyncMessage> messages;
}

class _UploadFailure implements Exception {
  const _UploadFailure(this.message, {this.detail});
  final String message;
  final String? detail;
}

class OfflinePolicyEnrollmentRepository {
  const OfflinePolicyEnrollmentRepository(
    this._database,
    this._remote,
    this._renewals, {
    PolicyMasterData? Function()? masterData,
    DateTime Function()? clock,
  }) : _masterData = masterData,
       _clock = clock;

  final PolicyEnrollmentDatabase _database;
  final PolicyEnrollmentRepository _remote;
  final PolicyRenewalRepository _renewals;
  final PolicyMasterData? Function()? _masterData;
  final DateTime Function()? _clock;

  Future<void> save(OfflinePolicyEnrollment enrollment) =>
      _database.save(enrollment);

  Future<void> delete(String enrollmentId) => _database.delete(enrollmentId);

  Future<List<PolicyEnrollmentRecord>> pending() => _database.pending();

  Future<OfflinePolicyEnrollment?> find(String enrollmentId) async =>
      (await pending())
          .map((record) => record.enrollment)
          .where((enrollment) => enrollment.id == enrollmentId)
          .firstOrNull;

  Future<OfflinePolicyEnrollment> addMember(
    String enrollmentId,
    PolicyInsureeDraft member,
  ) => _database.addMember(enrollmentId, member);

  /// Insurance numbers stored locally, except [exclude] (APK
  /// `isNewCsuNumber` reads every `tblInsuree` row).
  Future<List<String>> localInsureeNumbers({String? exclude}) async {
    final numbers = [
      for (final record in await pending())
        for (final insuree in record.enrollment.insurees)
          insuree.normalizedChfId,
    ];
    if (exclude != null) numbers.remove(exclude.trim());
    return numbers;
  }

  /// APK `IsReceiptNumberUnique`: no local premium uses the receipt
  /// (case-insensitive, trimmed).
  Future<bool> isReceiptUnique(String receipt) async {
    final wanted = receipt.trim().toLowerCase();
    for (final record in await pending()) {
      for (final premium in record.enrollment.premiums) {
        if (premium.receipt.trim().toLowerCase() == wanted) return false;
      }
    }
    return true;
  }

  Future<void> saveInsureeUpdate(OfflineInsureeUpdate update) =>
      _database.saveInsureeUpdate(update);

  Future<List<InsureeUpdateRecord>> pendingInsureeUpdates() =>
      _database.pendingInsureeUpdates();

  Future<void> saveRenewal(OfflinePolicyRenewal renewal) =>
      _database.saveRenewal(renewal);

  Future<List<PolicyRenewalRecord>> pendingRenewals() =>
      _database.pendingRenewals();

  /// Deletes a renewal saved on the device (not yet sent).
  Future<void> deleteRenewal(String id) => _database.deleteRenewal(id);

  Future<Set<int>> handledRenewalIds() => _database.handledRenewalIds();

  /// Marks a renewal already sent to the server (online discontinue).
  Future<void> markRenewalSynced(String id) => _database.markRenewalSynced(id);

  /// Runs one synchronization at a time across every screen. A second call
  /// while one is running joins it instead of re-sending the same mutations.
  Future<PolicyEnrollmentSyncResult> synchronize() =>
      _inFlight ??= _synchronize().whenComplete(() => _inFlight = null);

  static Future<PolicyEnrollmentSyncResult>? _inFlight;

  Future<PolicyEnrollmentSyncResult> _synchronize() async {
    var synced = 0;
    var failed = 0;
    final messages = <PolicySyncMessage>[];
    final masterData = _masterData?.call();
    final rules = masterData?.rules ?? PolicyRules(const []);

    for (final record in await pending()) {
      final enrollment = record.enrollment;
      final chfId = enrollment.family.head.normalizedChfId;
      // APK Enrol(1): families without policy / premium are not uploaded.
      final validation = _validate(enrollment, rules);
      if (validation != null) {
        messages.add(PolicySyncMessage(chfId, validation));
        await _database.markFailed(enrollment.id, '[$chfId] $validation');
        failed++;
        continue;
      }
      try {
        if (enrollment.application == PolicyApplication.csu) {
          await _uploadCsu(enrollment, masterData);
        } else {
          await _uploadHiv(enrollment);
        }
        await _database.markSynced(enrollment.id);
        await _database.photos.deleteEnrollment(enrollment.id);
        synced++;
      } on _UploadFailure catch (failure) {
        final message = PolicySyncMessage(
          chfId,
          failure.message,
          detail: failure.detail,
        );
        messages.add(message);
        await _database.markFailed(enrollment.id, message);
        failed++;
      }
    }

    for (final record in await pendingInsureeUpdates()) {
      final update = record.update;
      try {
        await _remote.updateInsuree(
          update.insuree,
          clientMutationId: update.id,
        );
        await _remote.waitForMutation(update.id);
        await _database.markInsureeUpdateSynced(update.id);
        synced++;
      } catch (error) {
        messages.add(
          PolicySyncMessage(
            update.insuree.normalizedChfId,
            PolicySyncMessages.serverError,
            detail: '$error',
          ),
        );
        await _database.markInsureeUpdateFailed(update.id, error);
        failed++;
      }
    }

    for (final record in await pendingRenewals()) {
      final renewal = record.renewal;
      try {
        if (renewal.discontinue && renewal.renewalUuid.isNotEmpty) {
          await _renewals.deleteRenewal(renewal.renewalUuid);
        } else {
          await _renewals.deleteRenewalById(renewal.renewalId);
        }
        await _database.markRenewalSynced(renewal.id);
        messages.add(
          PolicySyncMessage(renewal.chfId, PolicySyncMessages.renewalAccepted),
        );
        synced++;
      } catch (error) {
        messages.add(
          PolicySyncMessage(
            renewal.chfId,
            PolicySyncMessages.serverError,
            detail: '$error',
          ),
        );
        await _database.markRenewalFailed(renewal.id, error);
        failed++;
      }
    }
    return PolicyEnrollmentSyncResult(
      synced: synced,
      failed: failed,
      messages: List.unmodifiable(messages),
    );
  }

  static String? _validate(
    OfflinePolicyEnrollment enrollment,
    PolicyRules rules,
  ) {
    if (rules.policyRequired && enrollment.policies.isEmpty) {
      return PolicySyncMessages.withoutPolicy;
    }
    if (rules.contributionRequired && enrollment.premiums.isEmpty) {
      return PolicySyncMessages.withoutPremium;
    }
    return null;
  }

  /// CSU APK `uploadEnrols`: the family must already exist on the server;
  /// families and insurees are never created.
  Future<void> _uploadCsu(
    OfflinePolicyEnrollment enrollment,
    PolicyMasterData? masterData,
  ) async {
    final chfId = enrollment.family.head.normalizedChfId;
    try {
      final family = await _remote.familyForHead(chfId);
      final dob = family.headDateOfBirth;
      if (dob == null) {
        throw const _UploadFailure(PolicySyncMessages.serverError);
      }
      final today = _clock?.call() ?? DateTime.now();
      final age = PolicyMath.age(dob, today);
      for (var index = 0; index < enrollment.policies.length; index++) {
        var policy = enrollment.policies[index];
        final product = masterData?.products
            .where((item) => item.id == policy.productId)
            .firstOrNull;
        final minAge = product?.minAge ?? 0;
        final maxAge = product?.maxAge ?? 0;
        if (minAge != 0 && age < minAge) {
          throw const _UploadFailure(PolicySyncMessages.minAge);
        } else if (maxAge != 0 && age > maxAge) {
          throw const _UploadFailure(PolicySyncMessages.maxAge);
        } else if (minAge < age && age < maxAge) {
          policy = policy.copyWith(
            expiryDate: PolicyMath.newExpiryDate(
              maxAge,
              policy.expiryDate,
              dob,
            ),
          );
        }
        final mutationId = '${enrollment.id}-policy-$index';
        await _once(
          mutationId,
          () => _remote.createPolicy(
            policy,
            application: PolicyApplication.csu,
            familyId: family.id,
            clientMutationId: mutationId,
          ),
          "Error while creating policy for beneficiary '$chfId'",
        );
        if (policy.premiums.isEmpty) continue;
        // APK CreatePolicy: premium failures are logged, not reported, except
        // HTTP errors other than 404.
        try {
          final policyUuid = await _remote.lastPolicyUuid(family.uuid);
          for (var p = 0; p < policy.premiums.length; p++) {
            final premiumId = '$mutationId-premium-$p';
            await _once(
              premiumId,
              () => _remote.createPremium(
                policy.premiums[p],
                application: PolicyApplication.csu,
                policyUuid: policyUuid,
                clientMutationId: premiumId,
              ),
              "Error while creating contribution for beneficiary '$chfId'",
            );
          }
        } on ApiError catch (error) {
          if (error.statusCode != null && error.statusCode != 404) rethrow;
          debugPrint('[PolicyUpload] premium skipped for $chfId: $error');
        } on _UploadFailure {
          rethrow;
        } catch (error) {
          debugPrint('[PolicyUpload] premium skipped for $chfId: $error');
        }
      }
    } on PolicyRecordNotFound {
      throw const _UploadFailure(PolicySyncMessages.recordNotFound);
    } on _UploadFailure {
      rethrow;
    } catch (error) {
      throw _failure(error);
    }
  }

  /// VIH APK `UpdateFamily.execute`: an existing head only receives the
  /// policies; otherwise the family is created and each member updated (when
  /// found by `GetInsureeInquire`) or created, then the policies.
  Future<void> _uploadHiv(OfflinePolicyEnrollment enrollment) async {
    final chfId = enrollment.family.head.normalizedChfId;
    try {
      FamilyServerReference family;
      try {
        family = await _remote.familyForHead(chfId);
      } on PolicyRecordNotFound {
        final familyMutationId = '${enrollment.id}-family';
        await _once(
          familyMutationId,
          () async => _remote.createFamily(
            enrollment.family.withHead(
              await _database.photos.inline(enrollment.family.head),
            ),
            clientMutationId: familyMutationId,
          ),
          "Error while create beneficiary '$chfId'",
        );
        family = await _remote.familyForHead(chfId);
        for (var index = 0; index < enrollment.members.length; index++) {
          final member = await _database.photos.inline(
            enrollment.members[index],
          );
          if (member.isHead) continue;
          final memberChfId = member.normalizedChfId;
          final mutationId = '${enrollment.id}-member-$index';
          String? uuid;
          try {
            uuid = await _remote.insureeUuid(memberChfId);
          } on PolicyRecordNotFound {
            uuid = null;
          }
          if (uuid != null) {
            final existing = uuid;
            await _once(
              mutationId,
              () => _remote.updateInsuree(
                member,
                uuid: existing,
                familyId: family.id,
                clientMutationId: mutationId,
              ),
              "Error while updating insuree '$memberChfId'",
            );
          } else {
            await _once(
              mutationId,
              () => _remote.createInsuree(
                member,
                familyId: family.id,
                clientMutationId: mutationId,
              ),
              "Error while creating insuree '$memberChfId'",
            );
          }
        }
      }
      for (var index = 0; index < enrollment.policies.length; index++) {
        final policy = enrollment.policies[index];
        final mutationId = '${enrollment.id}-policy-$index';
        await _once(
          mutationId,
          () => _remote.createPolicy(
            policy,
            application: PolicyApplication.hiv,
            familyId: family.id,
            clientMutationId: mutationId,
          ),
          'Error while creating policy',
        );
        if (policy.premiums.isEmpty) continue;
        // The VIH APK sends a client-generated policy UUID the server never
        // receives; the created policy is resolved like the CSU APK does.
        final policyUuid = await _remote.lastPolicyUuid(family.uuid);
        for (var p = 0; p < policy.premiums.length; p++) {
          final premiumId = '$mutationId-premium-$p';
          await _once(
            premiumId,
            () => _remote.createPremium(
              policy.premiums[p],
              application: PolicyApplication.hiv,
              policyUuid: policyUuid,
              clientMutationId: premiumId,
            ),
            'Error while creating premium',
          );
        }
      }
    } on _UploadFailure {
      rethrow;
    } catch (error) {
      throw _failure(error);
    }
  }

  /// Sends a mutation unless its stable client mutation ID already
  /// succeeded (a retry after an interrupted upload), then waits for it.
  Future<void> _once(
    String clientMutationId,
    Future<Object?> Function() send,
    String message,
  ) async {
    final previous = await _remote.mutationStatus(clientMutationId);
    if (previous?.succeeded == true) return;
    if (previous?.pending != true) await send();
    await _remote.waitForMutation(clientMutationId, message: message);
  }

  static _UploadFailure _failure(Object error) {
    if (error is ApiError &&
        (error.type == ApiErrorType.network ||
            error.type == ApiErrorType.timeout)) {
      return const _UploadFailure(PolicySyncMessages.interrupted);
    }
    return _UploadFailure(
      PolicySyncMessages.serverError,
      detail: error is PolicyMutationException ? error.message : '$error',
    );
  }
}
