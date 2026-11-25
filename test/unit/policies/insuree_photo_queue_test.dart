import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:openimis_claim_policy_app/feature/policies/data/offline/insuree_photo_store.dart';
import 'package:openimis_claim_policy_app/feature/policies/data/offline/policy_enrollment_database.dart';
import 'package:openimis_claim_policy_app/feature/policies/data/remote/policy_dtos.dart';
import 'package:openimis_claim_policy_app/feature/policies/models/offline_policy_enrollment.dart';
import 'package:openimis_claim_policy_app/feature/policies/models/policy_enrollment.dart';
import 'package:openimis_claim_policy_app/feature/policies/repositories/offline_policy_enrollment_repository.dart';

import 'policy_test_fakes.dart';

final _photo = base64Encode(List<int>.generate(64, (i) => i));

PolicyInsureeDraft _insuree(String chfId, {bool head = false}) =>
    PolicyInsureeDraft(
      chfId: chfId,
      lastName: ' ',
      otherNames: ' ',
      genderId: 'F',
      dateOfBirth: DateTime(1990),
      isHead: head,
      photoFilename: '$chfId.jpg',
      photoBase64: _photo,
    );

OfflinePolicyEnrollment _enrollment(String id) => OfflinePolicyEnrollment(
  id: id,
  family: PolicyFamilyDraft(
    application: PolicyApplication.hiv,
    locationId: 8,
    head: _insuree('HEAD001', head: true),
  ),
  members: [_insuree('MEMBER01')],
  policies: [policyDraft()],
  createdAt: DateTime.utc(2026),
);

void main() {
  late Directory root;
  late InsureePhotoStore photos;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('insuree_photos_test');
    photos = InsureePhotoStore(root: () async => root);
  });
  tearDown(() => root.delete(recursive: true));

  test(
    'queued payload stores photo paths, not base64, and is versioned',
    () async {
      final database = PolicyEnrollmentDatabase.withPhotoStore(photos);
      await database.save(_enrollment('e-1'));

      final stored = (await database.pending()).single.enrollment;
      final json = stored.toJson();
      expect(
        json['schemaVersion'],
        OfflinePolicyEnrollment.currentSchemaVersion,
      );
      expect(stored.family.head.photoBase64, isNull);
      expect(stored.members.single.photoBase64, isNull);
      expect(File(stored.family.head.photoPath!).existsSync(), isTrue);
      expect(jsonEncode(json), isNot(contains(_photo)));
    },
  );

  test('photos are re-attached for upload and deleted after sync', () async {
    final database = PolicyEnrollmentDatabase.withPhotoStore(photos);
    await database.save(_enrollment('e-2'));
    final remote = FakePolicyRemote();
    final repository = OfflinePolicyEnrollmentRepository(
      database,
      remote,
      FakeRenewalRemote(),
    );

    final result = await repository.synchronize();

    expect(result.synced, 1);
    expect(remote.createdFamilies.single.head.photoBase64, _photo);
    expect(remote.createdInsurees.single.photoBase64, _photo);
    expect(
      PolicyMutationInputs.createInsuree(
        remote.createdInsurees.single,
        familyId: 1,
        clientMutationId: 'm',
      )['photo'],
      {'filename': 'MEMBER01.jpg', 'photo': _photo},
    );
    expect(Directory('${root.path}/e-2').existsSync(), isFalse);
  });

  test('a missing photo file drops the photo instead of failing', () async {
    final stored = await photos.externalize('e-4', 'head', _insuree('X1'));
    await File(stored.photoPath!).delete();
    final restored = await photos.inline(stored);
    expect(restored.hasPhoto, isFalse);
  });

  test('version 1 payloads (inline photos, no version) still load', () {
    final legacy = _enrollment('e-5').toJson()..remove('schemaVersion');
    expect(OfflinePolicyEnrollment.schemaVersionOf(legacy), 1);
    final restored = OfflinePolicyEnrollment.fromJson(
      Map<String, dynamic>.from(jsonDecode(jsonEncode(legacy)) as Map),
    );
    expect(restored.family.head.photoBase64, _photo);
  });
}
