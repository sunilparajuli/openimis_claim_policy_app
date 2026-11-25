/// GraphQL documents used by the insuree enquiry feature. Update the DTO in
/// `remote/insuree_dtos.dart` together with any field change here.
abstract final class InsureeQueries {
  /// `GetInsureeInquire` of Claims CSU 2.4.5, Policies CSU 2.4.5 and
  /// Policies VIH 2.4.2. Claims selects `id`, VIH selects `uuid`; both are
  /// requested here. Keep the operation name: tests and fakes match on it.
  static const inquire = r'''
query GetInsureeInquire($chfId: String) {
  insurees(chfId: $chfId, ignoreLocation: true) {
    edges {
      node {
        id
        uuid
        chfId
        lastName
        otherNames
        dob
        family { uuid }
        gender { gender }
        photos { folder filename photo }
        insureePolicies {
          edges {
            node {
              policy {
                product {
                  name
                  code
                  ceiling
                  ceilingIp
                  ceilingOp
                  deductible
                  deductibleIp
                  deductibleOp
                  maxNoAntenatal
                  maxAmountAntenatal
                  maxNoSurgery
                  maxAmountSurgery
                  maxNoConsultation
                  maxAmountConsultation
                  maxNoDelivery
                  maxAmountDelivery
                  maxNoHospitalization
                  maxAmountHospitalization
                  maxMembers
                  maxNoVisits
                  maxInstallments
                  maxCeilingPolicy
                  maxCeilingPolicyIp
                  maxCeilingPolicyOp
                  maxPolicyExtraMember
                  maxPolicyExtraMemberIp
                  maxPolicyExtraMemberOp
                }
                enrollDate
                expiryDate
                status
                value
              }
            }
          }
        }
      }
    }
  }
}''';
}
