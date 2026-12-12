/// GraphQL documents used by the claims feature.
///
/// Selections copy the Cameroon Claims CSU APK 2.4.5 (`claimManagement/src/
/// main/graphql`). Operation names are stable identifiers: tests and the demo
/// server (`claims_demo_server.dart`) match on them. Change field selections
/// here when the openIMIS schema changes, then update `claim_dtos.dart`.
abstract final class ClaimQueries {
  /// Catalogue queries are paged with a row `offset` that grows by this step
  /// (APK `page = page + 100`) until `pageInfo.hasNextPage` is false.
  static const pageStep = 100;

  /// APK `GetControls`.
  static const controls = r'''
query GetControls {
  control {
    edges { node { name usage adjustability } }
  }
}''';

  /// APK `GetClaimAdmins`, paged with `offset`.
  static const claimAdmins = r'''
query GetClaimAdmins($offset: Int) {
  claimAdmins(offset: $offset) {
    pageInfo { hasNextPage }
    edges {
      node {
        id
        code
        lastName
        otherNames
        healthFacility { id code }
        userSet {
          edges {
            node {
              iUser {
                programSet { edges { node { idProgram } } }
              }
            }
          }
        }
      }
    }
  }
}''';

  /// APK `GetHealthFacility` (file `GetFosa.graphql`), paged with `offset`.
  static const healthFacilities = r'''
query GetHealthFacility($offset: Int) {
  healthFacilities(offset: $offset) {
    pageInfo { hasNextPage }
    edges {
      node {
        id
        code
        program { edges { node { idProgram } } }
      }
    }
  }
}''';

  /// APK `GetDiagnosis`, paged with `offset`.
  static const diagnoses = r'''
query ClaimDiagnoses($offset: Int) {
  diagnoses(offset: $offset) {
    pageInfo { hasNextPage }
    edges { node { id code name } }
  }
}''';

  /// APK `GetPrograms`; the APK always sends `first: 10`.
  static const programs = r'''
query ClaimPrograms($first: Int) {
  program(first: $first) {
    edges { node { idProgram code nameProgram } }
  }
}''';

  static const programsFirst = 10;

  /// APK `GetServices`, paged with `offset`, filtered by health facility.
  static const services = r'''
query GetServices($offset: Int, $hfId: ID) {
  medicalServices(offset: $offset, healthFacilityId: $hfId) {
    pageInfo { hasNextPage }
    edges {
      node {
        id
        code
        name
        packagetype
        type
        price
        careType
        program { idProgram code nameProgram }
        serviceserviceSet {
          service { id code name }
          qtyProvided
          priceAsked
        }
        servicesLinked {
          item { id code name }
          qtyProvided
          priceAsked
        }
        healthFacility { id name code }
      }
    }
  }
}''';

  /// APK `GetMedications`, paged with `offset` (not filtered by facility).
  static const medications = r'''
query GetMedications($offset: Int) {
  medicalItems(offset: $offset) {
    pageInfo { hasNextPage }
    edges {
      node {
        id
        code
        name
        type
        price
        careType
        program { idProgram }
      }
    }
  }
}''';

  /// APK `GetPaymentList`: price list of the administrator's facility.
  static const paymentList = r'''
query ClaimMobileSetup($code: String) {
  claimAdmins(code: $code) {
    edges {
      node {
        id
        code
        healthFacility {
          id
          code
          name
          servicesPricelist { details { edges { node { service { code name price program { idProgram } } } } } }
          itemsPricelist { details { edges { node { item { code name price program { idProgram } } } } } }
        }
      }
    }
  }
}''';

  /// APK `GetInsuree`.
  static const insuree = r'''
query ClaimInsuree($chfId: String) {
  insurees(chfId: $chfId, ignoreLocation: true) {
    edges {
      node {
        id
        chfId
        lastName
        otherNames
        dob
        family { uuid }
        currentVillage { id }
      }
    }
  }
}''';

  /// APK `ValidateClaimCode`: `true` when the code is still free.
  static const validateClaimCode = r'''
query ValidateClaimCode($claimCode: String!) {
  validateClaimCode(claimCode: $claimCode)
}''';

  /// APK `ChequeImportLine` (file `ValidateChequeNumber.graphql`).
  static const chequeImportLine = r'''
query ChequeImportLine($chequeImportLineCode: String) {
  chequeimportline(chequeImportLineCode: $chequeImportLineCode) {
    edges { node { chequeImportLineCode chequeImportLineStatus } }
  }
}''';

  /// APK `CreateClaim`. The APK inlines the input; the server receives the
  /// same `CreateClaimMutationInput` fields here as variables.
  static const createClaim = r'''
mutation CreateMobileClaim($input: CreateClaimMutationInput!) {
  createClaim(input: $input) {
    clientMutationId
    internalId
  }
}''';

  /// APK `CreateClaimGraphQLRequest`: the input object inlined as a
  /// literal (no variables), named for tests and fakes.
  static String createClaimInline(String inputLiteral) =>
      'mutation CreateMobileClaim { createClaim(input: $inputLiteral) '
      '{ clientMutationId internalId } }';

  /// APK `CheckMutation`, polled every 1.5 s for up to 600 s.
  static const mutationStatus = r'''
query MobileClaimMutationStatus($clientMutationId: String) {
  mutationLogs(
    clientMutationId: $clientMutationId
    orderBy: ["-requestDateTime"]
  ) {
    edges { node { status error } }
  }
}''';

  /// APK `GetClaims` (Retrieve / SearchClaimsActivity). Not paged.
  static const claims = r'''
query GetClaims($claim_administrator_code: String, $status_claim: Int, $visit_date_from: Date, $visit_date_to: Date, $processed_date_from: Date, $processed_date_to: Date) {
  claims(
    admin_Code: $claim_administrator_code
    status: $status_claim
    dateClaimed_Gte: $visit_date_from
    dateClaimed_Lte: $visit_date_to
    dateProcessed_Lte: $processed_date_to
    dateProcessed_Gte: $processed_date_from
  ) {
    totalCount
    edges {
      node {
        uuid
        code
        healthFacility { code name }
        program { idProgram nameProgram code }
        insuree { chfId lastName otherNames }
        icd { name }
        icd1 { name }
        icd2 { name }
        icd3 { name }
        icd4 { name }
        dateClaimed
        dateFrom
        dateTo
        validityFrom
        validityTo
        visitType
        status
        claimed
        approved
        adjustment
        explanation
        guaranteeId
        services {
          qtyProvided
          qtyApproved
          priceAdjusted
          priceValuated
          explanation
          justification
          service { code name price packagetype }
        }
        items {
          qtyProvided
          qtyApproved
          priceAdjusted
          priceValuated
          explanation
          justification
          item { code name price }
        }
      }
    }
  }
}''';
}
