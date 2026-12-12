import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openimis_claim_policy_app/data/remote/api/client/openimis_mock_interceptor.dart';
import 'package:openimis_claim_policy_app/data/remote/api/service/dio_http_service.dart';
import 'package:openimis_claim_policy_app/feature/claims/models/claim_master_data.dart';
import 'package:openimis_claim_policy_app/feature/claims/models/claim_program.dart';
import 'package:openimis_claim_policy_app/feature/claims/models/claim_service_item_model.dart';
import 'package:openimis_claim_policy_app/feature/claims/models/claim_submission_model.dart';
import 'package:openimis_claim_policy_app/feature/claims/models/diagnosis_model.dart';
import 'package:openimis_claim_policy_app/feature/claims/repositories/claim_repository.dart';

ClaimMasterDataStore _store() => ClaimMasterDataStore()
  ..value = const ClaimMasterData(
    administrator: ClaimAdministratorProfile(
      id: '41',
      code: 'A1',
      displayName: 'Admin',
      healthFacilityCode: 'HF1',
      healthFacilityName: 'Facility',
      healthFacilityId: '31',
      programIds: ['1', '2'],
    ),
    diagnoses: [Diagnosis(id: '10', code: 'A09', name: 'Diagnosis')],
    services: [
      MedicalService(id: '1', code: 'S1', name: 'S', price: 1, programId: '1'),
      MedicalService(id: '2', code: 'S2', name: 'S', price: 1, programId: '2'),
      MedicalService(id: '3', code: 'S3', name: 'S', price: 1),
    ],
    items: [
      MedicationItem(id: '4', code: 'I1', name: 'I', price: 1, programId: '2'),
    ],
    programs: [
      ClaimProgram(id: '1', code: 'CSU', name: 'CSU'),
      ClaimProgram(id: '2', code: 'CCS', name: 'Chèque Santé'),
      ClaimProgram(id: '3', code: 'VIH', name: 'VIH'),
    ],
    healthFacilityProgramIds: ['2', '3', '1'],
  );

ClaimRepository _repository([ClaimMasterDataStore? store]) => ClaimRepository(
  DioHttpService(Dio(BaseOptions(baseUrl: 'https://example.test/'))),
  store ?? _store(),
);

void main() {
  test('Chèque Santé and PAL are recognised like the APK', () {
    expect(
      const ClaimProgram(
        id: '2',
        code: 'CCS',
        name: 'Chèque Santé',
      ).isChequeSante,
      isTrue,
    );
    expect(
      const ClaimProgram(
        id: '2',
        code: 'X',
        name: 'Cheque Santé',
      ).isChequeSante,
      isTrue,
    );
    expect(
      const ClaimProgram(id: '3', code: 'VIH', name: 'VIH').isChequeSante,
      isFalse,
    );
    expect(
      const ClaimProgram(id: '4', code: 'PAL', name: 'Palu').isPal,
      isTrue,
    );
  });

  test('programmes are facility ∩ administrator, in GetPrograms order', () {
    expect(_repository().getEligiblePrograms().map((p) => p.code), [
      'CSU',
      'CCS',
    ]);
    final noFacility = ClaimMasterDataStore()
      ..value = ClaimMasterData(
        administrator: _store().value!.administrator,
        diagnoses: const [],
        services: const [],
        items: const [],
        programs: _store().value!.programs,
      );
    expect(_repository(noFacility).getEligiblePrograms(), isEmpty);
  });

  test('services and items are filtered by programme id', () {
    final repository = _repository();
    const cheque = ClaimProgram(id: '2', code: 'CCS', name: 'Chèque Santé');
    expect(repository.servicesForProgram(cheque).map((s) => s.code), ['S2']);
    expect(repository.itemsForProgram(cheque).map((i) => i.code), ['I1']);
  });

  test('only accepts diagnosis and programme codes from local master data', () {
    final repository = _repository();
    expect(
      repository.containsDiagnosis(
        const Diagnosis(id: '10', code: 'A09', name: 'x'),
      ),
      isTrue,
    );
    expect(
      repository.containsDiagnosis(
        const Diagnosis(id: '11', code: 'A09', name: 'x'),
      ),
      isFalse,
    );
    expect(
      repository.containsProgram(
        const ClaimProgram(id: '3', code: 'CCS', name: 'x'),
      ),
      isFalse,
    );
  });

  test('demo server answers the whole upload sequence', () async {
    final dio = Dio(BaseOptions(baseUrl: 'https://example.test/'))
      ..interceptors.add(const OpenImisMockInterceptor(forceDemo: true));
    final repository = ClaimRepository(
      DioHttpService(dio),
      _store(),
      null,
      Duration.zero,
    );
    final outcome = await repository.uploadClaim(
      ClaimSubmission(
        claimCode: 'NEW1230001',
        claimPrefix: 'NEW123',
        healthFacility: 'HF1',
        claimAdmin: 'A1',
        insureeChfId: '120902348063',
        startDate: DateTime(2026, 1, 1),
        endDate: DateTime(2026, 1, 2),
        claimDate: DateTime(2026, 1, 2),
        visitType: ClaimVisitType.other,
        program: const ClaimProgram(id: '2', code: 'CCS', name: 'Chèque Santé'),
        primaryDiagnosis: const Diagnosis(code: 'A09', name: 'Diagnosis'),
      ),
    );
    // Demo cheques starting with NEW are unused.
    expect(outcome.message, ClaimUploadMessages.nonUsedChequeNumber);
  });
}
