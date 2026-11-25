import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:openimis_claim_policy_app/data/app_providers/app_provider.dart';
import 'package:openimis_claim_policy_app/feature/claims/data/demo/demo_offline_claims.dart';
import 'package:openimis_claim_policy_app/feature/claims/data/offline/claim_sqlite_database.dart';
import 'package:openimis_claim_policy_app/feature/claims/models/claim_submission_model.dart';
import 'package:openimis_claim_policy_app/feature/claims/repositories/claim_repository.dart';

/// Local claim store. In the APK "Post claim" only saves locally; claims are
/// sent later from Synchronize -> Upload claims.
class OfflineClaimRepository {
  OfflineClaimRepository([ClaimSqliteDatabase? db, Future<void>? ready])
    : _db = db ?? ClaimSqliteDatabase.instance,
      _ready = ready ?? Future<void>.value();

  final ClaimSqliteDatabase _db;

  /// Completes when the store is usable (demo seeding).
  final Future<void> _ready;
  Future<SyncResult>? _running;

  /// Saves a posted claim and returns its UUID.
  Future<String> saveClaim(ClaimSubmission submission, {String? claimUuid}) =>
      _db.saveClaim(submission, claimUuid: claimUuid);

  Future<List<OfflineClaimRecord>> getPendingClaims() async {
    await _ready;
    return _db.getPendingClaims();
  }

  Future<List<OfflineClaimRecord>> getClaimsForTab(ClaimListTab tab) async {
    await _ready;
    return _db.getClaimsForTab(tab);
  }

  Future<OfflineClaimRecord?> getClaim(String claimUuid) async {
    await _ready;
    return _db.getClaim(claimUuid);
  }

  Future<void> deleteClaim(String claimUuid) => _db.deleteClaim(claimUuid);

  Future<void> archiveClaim(String claimUuid) => _db.archiveClaim(claimUuid);

  Future<int> countPendingClaims() async {
    await _ready;
    return _db.countPendingClaims();
  }

  /// Accepted / Rejected / Entered (pending) counts with APK semantics.
  Future<ClaimStatusCounts> getClaimCounts() async {
    await _ready;
    final counts = await _db.getClaimCounts();
    return ClaimStatusCounts(
      accepted: counts[ClaimSqliteDatabase.statusAccepted] ?? 0,
      rejected: counts[ClaimSqliteDatabase.statusRejected] ?? 0,
      pending: counts[ClaimSqliteDatabase.statusEntered] ?? 0,
    );
  }

  Future<void> markClaimsExported(Iterable<OfflineClaimRecord> claims) async {
    for (final claim in claims) {
      await _db.markClaimExported(claim.claimUuid);
    }
  }

  /// Uploads every Entered claim.
  Future<SyncResult> syncAllPendingClaims(ClaimRepository remoteRepo) async {
    final pending = await getPendingClaims();
    return syncPendingClaims(pending, remoteRepo);
  }

  /// Uploads the selected claims one by one with the APK sequence
  /// ([ClaimRepository.uploadClaim]). Single-flight: a second call while an
  /// upload runs returns the running upload instead of sending twice.
  Future<SyncResult> syncPendingClaims(
    Iterable<OfflineClaimRecord> selectedClaims,
    ClaimRepository remoteRepo,
  ) {
    final running = _running;
    if (running != null) return running;
    final future = _sync(selectedClaims.toList(growable: false), remoteRepo);
    _running = future;
    return future.whenComplete(() => _running = null);
  }

  Future<SyncResult> _sync(
    List<OfflineClaimRecord> pending,
    ClaimRepository remoteRepo,
  ) async {
    var synced = 0;
    final failures = <ClaimSyncFailure>[];
    for (final record in pending) {
      final submission = record.submission;
      if (submission == null) {
        const message = 'Offline claim payload is unavailable';
        await _db.markClaimUploadFailed(record.claimUuid, message);
        failures.add(ClaimSyncFailure(record.claimCode, message));
        continue;
      }
      try {
        final outcome = await remoteRepo.uploadClaim(submission);
        if (outcome.isSuccess) {
          await _db.markClaimUploaded(record.claimUuid);
          synced++;
        } else {
          final detail = outcome.detail;
          await _db.markClaimUploadFailed(
            record.claimUuid,
            detail == null ? outcome.message! : '${outcome.message}\n$detail',
          );
          failures.add(
            ClaimSyncFailure(record.claimCode, outcome.message!, detail),
          );
        }
      } catch (error) {
        await _db.markClaimUploadFailed(record.claimUuid, error);
        failures.add(
          ClaimSyncFailure(
            record.claimCode,
            ClaimUploadMessages.serverError,
            error.toString(),
          ),
        );
      }
    }
    return SyncResult(
      syncedCount: synced,
      failedCount: failures.length,
      total: pending.length,
      failures: failures,
    );
  }
}

/// One claim that could not be uploaded: APK result line
/// `<claim code> : <message>`.
class ClaimSyncFailure {
  const ClaimSyncFailure(this.claimCode, this.message, [this.detail]);

  final String claimCode;

  /// English message key (see [ClaimUploadMessages]).
  final String message;
  final String? detail;
}

class SyncResult {
  final int syncedCount;
  final int failedCount;
  final int total;
  final List<ClaimSyncFailure> failures;

  const SyncResult({
    required this.syncedCount,
    required this.failedCount,
    required this.total,
    this.failures = const [],
  });
}

/// Home dashboard counts (APK `SQLHandler.getClaimCounts`).
class ClaimStatusCounts {
  const ClaimStatusCounts({
    required this.accepted,
    required this.rejected,
    required this.pending,
  });

  final int accepted;
  final int rejected;
  final int pending;
}

/// Recomputed whenever claims are saved, uploaded, deleted or archived.
final claimStatusCountsProvider = FutureProvider.autoDispose<ClaimStatusCounts>(
  (ref) {
    ref.watch(pendingClaimsCountProvider);
    return ref.watch(offlineClaimRepositoryProvider).getClaimCounts();
  },
);

/// Demo mode uses an in-memory store seeded with sample claims.
final offlineClaimRepositoryProvider = Provider<OfflineClaimRepository>((ref) {
  return ref.watch(appProvider).demoMode
      ? demoOfflineClaimRepository()
      : OfflineClaimRepository();
});

/// Riverpod Notifier for the count of pending offline claims
class PendingClaimsCountNotifier extends Notifier<int> {
  OfflineClaimRepository get _repo => ref.read(offlineClaimRepositoryProvider);

  @override
  int build() {
    refresh();
    return 0;
  }

  Future<void> refresh() async {
    state = await _repo.countPendingClaims();
  }

  /// "Post claim": saves the claim locally (status Entered).
  Future<String> saveOffline(
    ClaimSubmission submission, {
    String? claimUuid,
  }) async {
    final uuid = await _repo.saveClaim(submission, claimUuid: claimUuid);
    await refresh();
    return uuid;
  }

  Future<void> deleteClaim(String claimUuid) async {
    await _repo.deleteClaim(claimUuid);
    await refresh();
  }

  Future<void> archiveClaim(String claimUuid) async {
    await _repo.archiveClaim(claimUuid);
    await refresh();
  }

  Future<SyncResult> syncAll(ClaimRepository remoteRepo) async {
    final result = await _repo.syncAllPendingClaims(remoteRepo);
    await refresh();
    return result;
  }

  Future<SyncResult> syncSelected(
    Iterable<OfflineClaimRecord> claims,
    ClaimRepository remoteRepo,
  ) async {
    final result = await _repo.syncPendingClaims(claims, remoteRepo);
    await refresh();
    return result;
  }
}

final pendingClaimsCountProvider =
    NotifierProvider<PendingClaimsCountNotifier, int>(
      PendingClaimsCountNotifier.new,
    );
