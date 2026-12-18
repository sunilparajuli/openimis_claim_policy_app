import 'package:flutter_test/flutter_test.dart';
import 'package:openimis_claim_policy_app/feature/policies/data/offline/insuree_photo_store.dart';
import 'package:openimis_claim_policy_app/feature/policies/data/offline/policy_enrollment_database.dart';
import 'package:openimis_claim_policy_app/feature/policies/models/policy_enrollment.dart';
import 'package:openimis_claim_policy_app/feature/policies/models/policy_master_data.dart';
import 'package:openimis_claim_policy_app/feature/policies/models/policy_renewal.dart';
import 'package:openimis_claim_policy_app/feature/policies/repositories/offline_policy_enrollment_repository.dart';
import 'package:openimis_claim_policy_app/feature/policies/repositories/policy_enrollment_repository.dart';

import 'policy_test_fakes.dart';

void main() {
  late PolicyEnrollmentDatabase database;
  late FakePolicyRemote remote;
  late FakeRenewalRemote renewals;

  OfflinePolicyEnrollmentRepository repository({PolicyMasterData? data}) =>
      OfflinePolicyEnrollmentRepository(
        database,
        remote,
        renewals,
        masterData: () => data,
        clock: () => DateTime(2026, 6, 1),
      );

  setUp(() {
    database = PolicyEnrollmentDatabase.withPhotoStore(
      InsureePhotoStore(root: () async => null),
    );
    renewals = FakeRenewalRemote();
  });

  group('CSU upload (APK uploadEnrols)', () {
    test(
      'unknown head fails with RecordNotFound and creates nothing',
      () async {
        remote = FakePolicyRemote();
        await database.save(enrollment('csu-1'));

        final result = await repository().synchronize();

        expect(result.failed, 1);
        expect(
          result.messages.single.message,
          PolicySyncMessages.recordNotFound,
        );
        expect(remote.calls, ['GetFamily 123456']);
        expect(remote.createdFamilies, isEmpty);
        expect((await database.pending()).single.status, 'Error');
      },
    );

    test(
      'existing family: CreatePolicy, GetPolicy, CreatePremium; members never sent',
      () async {
        remote = FakePolicyRemote(
          families: {
            '123456': FamilyServerReference(
              id: 42,
              uuid: 'fam',
              headDateOfBirth: DateTime(1990, 1, 1),
            ),
          },
        );
        await database.save(
          enrollment(
            'csu-2',
            members: const [PolicyInsureeDraft(chfId: '654321')],
          ),
        );

        final result = await repository().synchronize();

        expect(result.synced, 1);
        expect(remote.calls, [
          'GetFamily 123456',
          'CreatePolicy',
          'GetPolicy fam',
          'CreatePremium',
        ]);
        expect(remote.createdPolicies.single.$2, PolicyApplication.csu);
        expect(remote.createdPolicies.single.$3, 42);
        expect(remote.createdPremiums.single.$3, 'policy-uuid');
        expect(await database.pending(), isEmpty);
      },
    );

    test('age limits use the server head DOB and cap the expiry', () async {
      final data = policyMasterData(
        products: [
          {'ProdId': 5, 'ProductCode': 'CSU01', 'MinAge': 18, 'MaxAge': 40},
        ],
      );
      remote = FakePolicyRemote(
        families: {
          '123456': FamilyServerReference(
            id: 42,
            uuid: 'fam',
            headDateOfBirth: DateTime(1986, 7, 1), // 39 on 2026-06-01
          ),
        },
      );
      await database.save(enrollment('csu-3'));
      await repository(data: data).synchronize();
      // Expiry 2027-01-14 is past the 40th birthday 2026-07-01.
      expect(remote.createdPolicies.single.$1.expiryDate, DateTime(2026, 7, 1));

      remote = FakePolicyRemote(
        families: {
          '123456': FamilyServerReference(
            id: 42,
            uuid: 'fam',
            headDateOfBirth: DateTime(2010, 1, 1),
          ),
        },
      );
      await database.save(enrollment('csu-4'));
      final tooYoung = await repository(data: data).synchronize();
      expect(tooYoung.messages.single.message, PolicySyncMessages.minAge);
      expect(remote.createdPolicies, isEmpty);
    });

    test('a rejected premium does not fail the CSU upload', () async {
      remote = FakePolicyRemote(
        families: {
          '123456': FamilyServerReference(
            id: 42,
            uuid: 'fam',
            headDateOfBirth: DateTime(1990),
          ),
        },
      )..failing.add('premium-0');
      await database.save(enrollment('csu-5'));
      final result = await repository().synchronize();
      expect(result.synced, 1);
    });

    test('families without policy or premium are not uploaded', () async {
      remote = FakePolicyRemote();
      await database.save(enrollment('csu-6', policies: const []));
      await database.save(
        enrollment(
          'csu-7',
          head: '999',
          policies: [policyDraft(premiums: [])],
        ),
      );
      final result = await repository().synchronize();
      expect(result.messages.map((m) => m.message), [
        PolicySyncMessages.withoutPolicy,
        PolicySyncMessages.withoutPremium,
      ]);
      expect(remote.calls, isEmpty);

      final allowed = policyMasterData(
        phoneDefaults: [
          {'RuleName': 'AllowFamilyWithoutPolicy', 'RuleValue': true},
          {'RuleName': 'AllowPolicyWithoutPremium', 'RuleValue': 'true'},
        ],
      );
      final retry = await repository(data: allowed).synchronize();
      expect(
        retry.messages.map((m) => m.message),
        everyElement(PolicySyncMessages.recordNotFound),
      );
    });

    test('a retry skips mutations that already succeeded', () async {
      remote = FakePolicyRemote(
        families: {
          '123456': FamilyServerReference(
            id: 42,
            uuid: 'fam',
            headDateOfBirth: DateTime(1990),
          ),
        },
      )..succeeded.add('csu-8-policy-0');
      await database.save(enrollment('csu-8'));
      await repository().synchronize();
      expect(remote.calls, isNot(contains('CreatePolicy')));
      expect(remote.calls, contains('CreatePremium'));
    });
  });

  group('VIH upload (APK UpdateFamily)', () {
    final member = PolicyInsureeDraft(
      chfId: 'TARV2',
      lastName: ' ',
      otherNames: ' ',
      genderId: 'M',
      dateOfBirth: DateTime(2000),
      relationshipId: 2,
    );
    final newMember = PolicyInsureeDraft(
      chfId: 'TARV3',
      genderId: 'F',
      dateOfBirth: DateTime(2001),
    );

    test('existing head: only policies and premiums', () async {
      remote = FakePolicyRemote(
        families: {'TARV1': const FamilyServerReference(id: 9, uuid: 'f9')},
      );
      await database.save(
        enrollment(
          'hiv-1',
          application: PolicyApplication.hiv,
          head: 'TARV1',
          members: [member],
        ),
      );
      final result = await repository().synchronize();
      expect(result.synced, 1);
      expect(remote.calls, [
        'GetFamily TARV1',
        'CreatePolicy',
        'GetPolicy f9',
        'CreatePremium',
      ]);
      expect(remote.createdPremiums.single.$2, PolicyApplication.hiv);
    });

    test(
      'new head: family, members updated or created, then policies',
      () async {
        remote = FakePolicyRemote(knownInsurees: {'TARV2': 'uuid-2'});
        await database.save(
          enrollment(
            'hiv-2',
            application: PolicyApplication.hiv,
            head: 'TARV1',
            members: [member, newMember],
          ),
        );
        final result = await repository().synchronize();
        expect(result.synced, 1);
        expect(remote.calls, [
          'GetFamily TARV1',
          'CreateFamily',
          'GetFamily TARV1',
          'GetInsureeInquire TARV2',
          'UpdateInsuree TARV2',
          'GetInsureeInquire TARV3',
          'CreateInsuree TARV3',
          'CreatePolicy',
          'GetPolicy new-family',
          'CreatePremium',
        ]);
        expect(remote.updatedInsurees.single.$2, 'uuid-2');
      },
    );

    test('a rejected VIH premium fails the upload', () async {
      remote = FakePolicyRemote(
        families: {'TARV1': const FamilyServerReference(id: 9, uuid: 'f9')},
      )..failing.add('premium-0');
      await database.save(
        enrollment('hiv-3', application: PolicyApplication.hiv, head: 'TARV1'),
      );
      final result = await repository().synchronize();
      expect(result.failed, 1);
      expect(result.messages.single.message, PolicySyncMessages.serverError);
      expect(
        result.messages.single.detail,
        contains('Error while creating premium'),
      );
    });

    test('concurrent synchronize calls share one run', () async {
      remote = FakePolicyRemote()
        ..createFamilyDelay = const Duration(milliseconds: 20);
      await database.save(
        enrollment('hiv-4', application: PolicyApplication.hiv, head: 'TARV1'),
      );
      final first = repository();
      final second = repository();
      await Future.wait([first.synchronize(), second.synchronize()]);
      expect(remote.createdFamilies, hasLength(1));
    });
  });

  group('renewals', () {
    test('upload and discontinue only delete the renewal', () async {
      remote = FakePolicyRemote();
      await database.saveRenewal(
        OfflinePolicyRenewal(
          id: 'r1',
          renewalId: 5,
          renewalUuid: 'renewal-5',
          officerCode: 'E1',
          chfId: '111',
          receiptNo: 'RC',
          productCode: 'CSU01',
          amount: '0',
          date: DateTime(2026),
          createdAt: DateTime(2026),
        ),
      );
      await database.saveRenewal(
        OfflinePolicyRenewal(
          id: 'r2',
          renewalId: 0,
          renewalUuid: '',
          officerCode: 'E1',
          chfId: '222',
          receiptNo: 'RD',
          productCode: 'CSU01',
          amount: '0',
          date: DateTime(2026),
          createdAt: DateTime(2026, 1, 2),
        ),
      );
      final result = await repository().synchronize();
      expect(renewals.deleted, ['renewal-5']);
      expect(result.synced, 1);
      expect(result.failed, 1); // unlisted renewal: not in GetRenewals
      expect(await database.handledRenewalIds(), {5, 0});
    });

    test('a saved renewal can be deleted before it is sent', () async {
      remote = FakePolicyRemote();
      await database.saveRenewal(
        OfflinePolicyRenewal(
          id: 'r1',
          renewalId: 5,
          renewalUuid: 'renewal-5',
          officerCode: 'E1',
          chfId: '111',
          receiptNo: 'RC',
          productCode: 'CSU01',
          amount: '0',
          date: DateTime(2026),
          createdAt: DateTime(2026),
        ),
      );
      await repository().deleteRenewal('r1');

      expect(await database.pendingRenewals(), isEmpty);
      // The server renewal is offered in the list again.
      expect(await database.handledRenewalIds(), isEmpty);
      await repository().synchronize();
      expect(renewals.deleted, isEmpty);
    });
  });
}
