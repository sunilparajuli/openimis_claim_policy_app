/// GraphQL documents used by the policies feature.
///
/// Operation names are stable identifiers (tests and the demo server match on
/// them); change field selections here when the openIMIS schema changes, then
/// update the matching DTO in `policy_dtos.dart`. Documents added for APK
/// parity keep the operation names of the Policies APKs (`GetPolicy`,
/// `CreatePremium`, `GetRenewals`, `DeleteRenewal`, `GetInsureeInquire`).
abstract final class PolicyQueries {
  static const createFamily = r'''
mutation CreateMobileFamily($input: CreateFamilyMutationInput!) {
  createFamily(input: $input) { clientMutationId internalId }
}''';

  static const createInsuree = r'''
mutation CreateMobileInsuree($input: CreateInsureeMutationInput!) {
  createInsuree(input: $input) { clientMutationId internalId }
}''';

  static const createPolicy = r'''
mutation CreateMobilePolicy($input: CreatePolicyMutationInput!) {
  createPolicy(input: $input) { clientMutationId internalId }
}''';

  /// APK `CreatePremium.graphql`.
  static const createPremium = r'''
mutation CreatePremium($input: CreatePremiumMutationInput!) {
  createPremium(input: $input) { clientMutationId internalId }
}''';

  static const updateInsuree = r'''
mutation UpdateMobileInsuree($input: UpdateInsureeMutationInput!) {
  updateInsuree(input: $input) { clientMutationId internalId }
}''';

  static const mutationStatus = r'''
query MobileMutationStatus($clientMutationId: String) {
  mutationLogs(
    clientMutationId: $clientMutationId
    orderBy: ["-requestDateTime"]
  ) {
    edges { node { status error } }
  }
}''';

  /// Selection of the APK `GetFamily` query (`FetchFamily`).
  static const familyByHead = r'''
query MobileFamilyByHead($headChfId: String) {
  families(headInsuree_ChfId: $headChfId, first: 1) {
    edges {
      node {
        legacyId
        id
        uuid
        headInsuree { chfId uuid phone }
        location { legacyId id uuid }
        poverty
        familyType { code }
        address
        ethnicity
        confirmationNo
        confirmationType { code }
        isOffline
        members(validityTo_Isnull: true) {
          edges {
            node {
              id
              chfId
              uuid
              phone
              head
              passport
              lastName
              otherNames
              dob
              gender { code }
              marital
              cardIssued
              relationship { id altLanguage }
              profession { id altLanguage }
              education { id altLanguage }
              email
              typeOfId { code altLanguage }
              healthFacility { id uuid legacyId }
              currentAddress
              geolocation
              currentVillage { id }
              photo { photo filename folder }
              offline
            }
          }
        }
      }
    }
  }
}''';

  /// APK `GetPolicy.graphql` (CSU `FetchPolicy.fetchPolicyUuid`).
  static const getPolicy = r'''
query GetPolicy($familyUuid: String!) {
  policiesByFamily(orderBy: "enrollDate", familyUuid: $familyUuid, last: 1) {
    edges {
      node {
        policyUuid
        policyId
        productCode
        productName
        officerCode
        officerName
        enrollDate
        effectiveDate
        startDate
        expiryDate
      }
    }
  }
}''';

  /// APK VIH `GetInsureeInquire` (only the fields the upload reads).
  static const insureeInquire = r'''
query GetInsureeInquire($chfId: String) {
  insurees(chfId: $chfId, ignoreLocation: true) {
    edges {
      node {
        uuid
        chfId
        lastName
        otherNames
        dob
        family { uuid }
      }
    }
  }
}''';

  static const insureeForEdit = r'''
query MobileInsureeForEdit($chfId: String) {
  insurees(chfId: $chfId, ignoreLocation: true, first: 1) {
    edges {
      node {
        uuid chfId lastName otherNames dob head phone email cardIssued
        gender { code }
        family { legacyId uuid }
      }
    }
  }
}''';

  /// APK `GetRenewals.graphql`.
  static const getRenewals = r'''
query GetRenewals {
  policyRenewals {
    edges {
      node {
        id
        uuid
        renewalPromptDate
        policy {
          id
          product { id code name }
          officer { id code }
        }
        insuree {
          id
          chfId
          lastName
          otherNames
          phone
          currentVillage { name }
        }
      }
    }
  }
}''';

  /// APK `DeleteRenewal.graphql`; the only renewal mutation the APK sends.
  static const deleteRenewal = r'''
mutation DeleteRenewal($input: DeletePolicyRenewalsMutationInput!) {
  deletePolicyRenewals(input: $input) { clientMutationId internalId }
}''';

  static const snapshotIndicators = r'''
query GetSnapshotPolicies($officerCode: String, $date: Date) {
  idle:policies(startDate_Lte:$date, expiryDate_Gte:$date, officer_Code:$officerCode, status:1) { totalCount }
  active:policies(startDate_Lte:$date, expiryDate_Gte:$date, officer_Code:$officerCode, status:2) { totalCount }
  suspended:policies(startDate_Lte:$date, expiryDate_Gte:$date, officer_Code:$officerCode, status:4) { totalCount }
  expired:policies(expiryDate:$date, officer_Code:$officerCode, status:8) { totalCount }
  ready:policies(startDate_Lte:$date, expiryDate_Gte:$date, officer_Code:$officerCode, status:16) { totalCount }
}''';

  static const cumulativeIndicators = r'''
query GetCumulativePolicies($officerCode: String, $from: Date, $to: Date) {
  new:policies(startDate_Lte:$from, expiryDate_Gte:$to, officer_Code:$officerCode, status:2, stage:"n") { totalCount }
  renewed:policies(startDate_Lte:$from, expiryDate_Gte:$to, officer_Code:$officerCode, status:2, stage:"r") { totalCount }
  suspended:policies(startDate_Lte:$from, expiryDate_Gte:$to, officer_Code:$officerCode, status:4) { totalCount }
  expired:policies(startDate_Lte:$from, expiryDate_Gte:$to, officer_Code:$officerCode, status:8) { totalCount }
}''';
}
