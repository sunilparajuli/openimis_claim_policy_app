import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:openimis_claim_policy_app/feature/claims/data/offline/claim_sqlite_database.dart';
import 'package:openimis_claim_policy_app/feature/claims/models/claim_service_item_model.dart';
import 'package:openimis_claim_policy_app/feature/claims/models/claim_submission_model.dart';
import 'package:openimis_claim_policy_app/feature/claims/models/diagnosis_model.dart';
import 'package:openimis_claim_policy_app/feature/claims/repositories/claim_repository.dart';
import 'package:openimis_claim_policy_app/feature/claims/repositories/offline_claim_repository.dart';
import 'package:openimis_claim_policy_app/feature/shared/widgets/shimmer_loading.dart';

class MockRemoteClaimRepository implements ClaimRepository {
  bool submitSuccess = true;
  final List<ClaimSubmission> submittedClaims = [];

  @override
  Future<ClaimUploadOutcome> uploadClaim(ClaimSubmission claim) async {
    if (!submitSuccess) {
      return const ClaimUploadOutcome.failure(
        ClaimUploadMessages.claimNumberExists,
      );
    }
    submittedClaims.add(claim);
    return const ClaimUploadOutcome.success();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  ClaimSubmission createSampleSubmission(String code) {
    return ClaimSubmission(
      claimCode: code,
      healthFacility: 'St. Mary Referral Hospital',
      claimAdmin: 'Dr. John Doe',
      insureeChfId: 'CHF-9823412',
      startDate: DateTime(2026, 1, 1),
      endDate: DateTime(2026, 1, 2),
      claimDate: DateTime(2026, 1, 2),
      visitType: ClaimVisitType.emergency,
      primaryDiagnosis: const Diagnosis(code: 'A09', name: 'Gastroenteritis'),
      services: [
        ClaimedService(
          service: const MedicalService(
            code: 'SRV001',
            name: 'General Consultation',
            price: 20.0,
          ),
          quantity: 1,
        ),
      ],
      items: [
        ClaimedItem(
          item: const MedicationItem(
            code: 'MED001',
            name: 'Amoxicillin',
            price: 5.0,
          ),
          quantity: 2,
        ),
      ],
    );
  }

  group('OfflineClaimRepository & SQLite schema', () {
    test(
      'saveClaim saves offline claim and increments pending count',
      () async {
        final repo = OfflineClaimRepository();
        final initialCount = await repo.countPendingClaims();

        final claim1 = createSampleSubmission('CLM-TEST-001');
        await repo.saveClaim(claim1);

        final countAfter = await repo.countPendingClaims();
        expect(countAfter, equals(initialCount + 1));

        final pending = await repo.getPendingClaims();
        final savedRecord = pending.firstWhere(
          (r) => r.claimCode == 'CLM-TEST-001',
        );
        expect(savedRecord.insureeChfId, equals('CHF-9823412'));
        expect(savedRecord.totalAmount, equals(30.0)); // 20 + 2*5 = 30
        expect(savedRecord.uploadStatus, equals('Entered'));
      },
    );

    test(
      'syncAllPendingClaims uploads pending claims and marks them uploaded',
      () async {
        final repo = OfflineClaimRepository();
        final mockRemote = MockRemoteClaimRepository();

        final claim2 = createSampleSubmission('CLM-SYNC-002');
        await repo.saveClaim(claim2);

        final result = await repo.syncAllPendingClaims(mockRemote);
        expect(result.syncedCount, greaterThanOrEqualTo(1));
        expect(result.failedCount, equals(0));

        final remaining = await repo.getPendingClaims();
        final syncedRecord = remaining.where(
          (r) => r.claimCode == 'CLM-SYNC-002',
        );
        expect(syncedRecord.isEmpty, isTrue);
      },
    );

    test(
      'PendingClaimsCountNotifier tracks and updates state via ProviderContainer',
      () async {
        final container = ProviderContainer();
        final claim = createSampleSubmission('CLM-NOTIF-003');
        await container
            .read(pendingClaimsCountProvider.notifier)
            .saveOffline(claim);
        expect(container.read(pendingClaimsCountProvider), greaterThan(0));

        final mockRemote = MockRemoteClaimRepository();
        await container
            .read(pendingClaimsCountProvider.notifier)
            .syncAll(mockRemote);
        expect(container.read(pendingClaimsCountProvider), equals(0));
      },
    );

    test('syncPendingClaims uploads only the selected claims', () async {
      final repo = OfflineClaimRepository();
      final mockRemote = MockRemoteClaimRepository();
      final suffix = DateTime.now().microsecondsSinceEpoch;
      final firstCode = 'CLM-SELECT-ONE-$suffix';
      final secondCode = 'CLM-SELECT-TWO-$suffix';
      await repo.saveClaim(createSampleSubmission(firstCode));
      await repo.saveClaim(createSampleSubmission(secondCode));

      final pending = await repo.getPendingClaims();
      final selected = pending.firstWhere(
        (record) => record.claimCode == firstCode,
      );
      final result = await repo.syncPendingClaims([selected], mockRemote);

      expect(result.total, 1);
      expect(result.syncedCount, 1);
      expect(mockRemote.submittedClaims.map((claim) => claim.claimCode), [
        firstCode,
      ]);
      final remaining = await repo.getPendingClaims();
      expect(remaining.any((record) => record.claimCode == firstCode), isFalse);
      expect(remaining.any((record) => record.claimCode == secondCode), isTrue);
    });
  });

  group('APK listing tabs, delete, archive, failures', () {
    test('accepted claims leave Entered; archive hides them', () async {
      final repo = OfflineClaimRepository(ClaimSqliteDatabase.inMemory());
      final uuid = await repo.saveClaim(createSampleSubmission('TAB-1'));
      await repo.saveClaim(createSampleSubmission('TAB-2'));
      expect(
        (await repo.getClaimsForTab(
          ClaimListTab.entered,
        )).map((c) => c.claimCode),
        containsAll(['TAB-1', 'TAB-2']),
      );
      final pending = await repo.getPendingClaims();
      await repo.syncPendingClaims(
        pending.where((c) => c.claimUuid == uuid),
        MockRemoteClaimRepository(),
      );
      expect(
        (await repo.getClaimsForTab(
          ClaimListTab.accepted,
        )).map((c) => c.claimCode),
        ['TAB-1'],
      );
      final counts = await repo.getClaimCounts();
      expect((counts.accepted, counts.pending, counts.rejected), (1, 1, 0));
      await repo.archiveClaim(uuid);
      expect(await repo.getClaimsForTab(ClaimListTab.accepted), isEmpty);
    });

    test('failed upload stays Entered with the APK message', () async {
      final repo = OfflineClaimRepository(ClaimSqliteDatabase.inMemory());
      await repo.saveClaim(createSampleSubmission('FAIL-1'));
      final result = await repo.syncAllPendingClaims(
        MockRemoteClaimRepository()..submitSuccess = false,
      );
      expect(result.failures.single.claimCode, 'FAIL-1');
      expect(result.failures.single.message, 'Claim number already exists');
      expect(
        (await repo.getClaimsForTab(ClaimListTab.entered)).single.uploadStatus,
        'Error',
      );
    });

    test('editing keeps the UUID; delete removes the claim', () async {
      final repo = OfflineClaimRepository(ClaimSqliteDatabase.inMemory());
      final uuid = await repo.saveClaim(createSampleSubmission('EDIT-1'));
      await repo.saveClaim(createSampleSubmission('EDIT-2'), claimUuid: uuid);
      final stored = await repo.getClaim(uuid);
      expect(stored?.submission?.claimCode, 'EDIT-2');
      await repo.deleteClaim(uuid);
      expect(await repo.getClaim(uuid), isNull);
    });
  });

  group('Shimmer Loading Widgets', () {
    testWidgets('Shimmer and ShimmerBox render properly without error', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Shimmer(child: ShimmerBox(width: 100, height: 20)),
          ),
        ),
      );

      expect(find.byType(Shimmer), findsOneWidget);
      expect(find.byType(ShimmerBox), findsOneWidget);
    });

    testWidgets('InsureeVerificationShimmer renders skeleton structure', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: InsureeVerificationShimmer())),
      );

      expect(find.byType(InsureeVerificationShimmer), findsOneWidget);
      expect(find.byType(ShimmerCircle), findsOneWidget);
    });

    testWidgets('ClaimListShimmer renders list placeholders', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: ClaimListShimmer(count: 3))),
      );

      expect(find.byType(ClaimListShimmer), findsOneWidget);
      expect(find.byType(Card), findsNWidgets(3));
    });
  });
}
