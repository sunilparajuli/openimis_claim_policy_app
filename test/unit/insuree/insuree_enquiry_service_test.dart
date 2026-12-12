import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:openimis_claim_policy_app/data/remote/api/error/api_error.dart';
import 'package:openimis_claim_policy_app/feature/insuree/data/local/insuree_enquiry_cache.dart';
import 'package:openimis_claim_policy_app/feature/insuree/models/insuree_model.dart';
import 'package:openimis_claim_policy_app/feature/insuree/presentation/insuree_enquiry_page.dart';
import 'package:openimis_claim_policy_app/feature/insuree/repositories/insuree_enquiry_service.dart';
import 'package:openimis_claim_policy_app/feature/insuree/repositories/insuree_repository.dart';

class FakeInsureeRepository implements InsureeRepository {
  Object? failure;
  Insuree? insuree;
  final downloads = <String>[];

  @override
  Future<Insuree?> getInsureeByChfId(String chfId) async {
    if (failure != null) throw failure!;
    return insuree;
  }

  @override
  Future<Uint8List?> downloadPhoto(String photoPath) async {
    downloads.add(photoPath);
    return Uint8List.fromList([9, 9]);
  }
}

const policy = InsureePolicy(
  code: 'CSU01',
  name: 'CSU Standard',
  status: InsureePolicyStatus.active,
  expiryDate: '2027-01-09',
  deductibleType: 1.1,
  deductibleIp: 0,
  ceilingIp: 300000,
  ceilingOp: 150000,
  totalVisitsLeft: 3,
  consultationAmountLeft: 2500.5,
);

void main() {
  late FakeInsureeRepository repository;
  late InsureeEnquiryCache cache;
  late InsureeEnquiryService service;

  setUp(() {
    repository = FakeInsureeRepository();
    cache = InsureeEnquiryCache.memory();
    service = InsureeEnquiryService(repository, cache);
  });

  test(
    'online result downloads the photo and fills the offline table',
    () async {
      repository.insuree = const Insuree(
        chfId: '123456789',
        fullName: 'DOE Jane',
        dob: '1985-02-01',
        gender: 'Female',
        photoPath: 'Images/Updated/a.jpg',
        policies: [policy],
      );
      final online = await service.enquire('123456789');
      expect(online!.offline, isFalse);
      expect(online.insuree.photoBytes, [9, 9]);
      expect(repository.downloads, ['Images/Updated/a.jpg']);

      repository.failure = const ApiError(
        type: ApiErrorType.network,
        message: 'No internet connection',
      );
      final offline = await service.enquire(' 123456789 ');
      expect(offline!.offline, isTrue);
      expect(offline.insuree.fullName, 'DOE Jane');
      expect(offline.insuree.photoBytes, [9, 9]);
      final cached = offline.insuree.policies.single;
      expect(cached.code, 'CSU01');
      expect(cached.status, InsureePolicyStatus.active);
      expect(cached.ceilingOp, 150000);
      // Like tblPolicyInquiry, balances are not kept offline.
      expect(cached.totalVisitsLeft, isNull);
    },
  );

  test('offline without cached data is "not found"', () async {
    repository.failure = const ApiError(
      type: ApiErrorType.timeout,
      message: 'Request timeout',
    );
    expect(await service.enquire('000'), isNull);
  });

  test('server errors are not hidden behind the offline cache', () async {
    repository.failure = const ApiError(
      type: ApiErrorType.server,
      message: 'boom',
    );
    expect(service.enquire('000'), throwsA(isA<ApiError>()));
  });

  test('balance lines follow APK order and hide N controls', () {
    final lines = enquiryBalanceLines(policy, {'TotalVisitsLeft'}, (s) => s);
    expect(lines, ['Consultation amount left: 2500.5']);
    expect(enquiryBalanceLines(policy, const {}, (s) => s), [
      'Total visits left: 3',
      'Consultation amount left: 2500.5',
    ]);
  });

  test('coverage label follows the Policies APK rule', () {
    expect(const Insuree(chfId: '1', fullName: 'x').isCovered, isFalse);
    expect(
      const Insuree(
        chfId: '1',
        fullName: 'x',
        policies: [InsureePolicy(code: 'A', name: 'A', status: 'EXPIRED')],
      ).isCovered,
      isFalse,
    );
    expect(
      const Insuree(chfId: '1', fullName: 'x', policies: [policy]).isCovered,
      isTrue,
    );
  });
}
