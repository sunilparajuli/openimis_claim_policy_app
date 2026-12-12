import 'package:openimis_claim_policy_app/feature/claims/data/offline/claim_sqlite_database.dart';
import 'package:openimis_claim_policy_app/feature/claims/models/claim_program.dart';
import 'package:openimis_claim_policy_app/feature/claims/models/claim_service_item_model.dart';
import 'package:openimis_claim_policy_app/feature/claims/models/claim_submission_model.dart';
import 'package:openimis_claim_policy_app/feature/claims/models/diagnosis_model.dart';
import 'package:openimis_claim_policy_app/feature/claims/repositories/offline_claim_repository.dart';

/// Demo-mode local claim store: in memory, seeded with one claim per
/// listing tab plus a few more.
OfflineClaimRepository demoOfflineClaimRepository() {
  final db = ClaimSqliteDatabase.inMemory();
  Future<void> seed() async {
    for (final (code, status) in const [
      ('CLM-78401', null),
      ('CLM-78402', null),
      ('CLM-78390', ClaimSqliteDatabase.statusAccepted),
      ('CLM-78385', ClaimSqliteDatabase.statusAccepted),
      ('CLM-78350', ClaimSqliteDatabase.statusRejected),
    ]) {
      final uuid = await db.saveClaim(_claim(code));
      if (status != null) await db.addUploadStatus(uuid, status);
    }
  }

  return OfflineClaimRepository(db, seed());
}

ClaimSubmission _claim(String code) => ClaimSubmission(
  claimCode: code,
  healthFacility: 'RAHOS001',
  claimAdmin: 'RHOS0011',
  insureeChfId: '120902348063480',
  startDate: DateTime(2026, 10, 7),
  endDate: DateTime(2026, 10, 8),
  claimDate: DateTime(2026, 10, 8),
  visitType: ClaimVisitType.other,
  program: const ClaimProgram(id: '1', code: 'CSU', name: 'CSU'),
  primaryDiagnosis: const Diagnosis(
    code: 'A09',
    name: 'Infectious gastroenteritis and colitis',
  ),
  services: [
    ClaimedService(
      service: const MedicalService(
        code: 'A1',
        name: 'Consultation',
        price: 15,
      ),
    ),
  ],
  items: [
    ClaimedItem(
      item: const MedicationItem(
        code: '0176',
        name: 'Oral Rehydration Salts',
        price: 2.5,
      ),
      quantity: 2,
    ),
  ],
);
