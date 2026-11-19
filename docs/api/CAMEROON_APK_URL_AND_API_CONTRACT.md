# Cameroon mobile APK URL and API contract audit

Date: 2026-11-19  
Scope: read-only comparison of the three APKs in `/Users/hisoka/openimis/cameroon/apps` with the current Flutter application.  
Purpose: establish the URL patterns, request parameters, and compatibility questions before changing Flutter code.

## Executive summary

The three Java apps use the same openIMIS host and authentication mechanism. The current Flutter app already matches the base login, master-data, GraphQL, claim creation, enrolment, and policy-reporting patterns in several important areas. It is **not yet API-compatible for every screen that is visible in Flutter**.

The highest-priority contract gaps are:

1. Flutter policy renewal uses a different, apparently non-openIMIS input contract.
2. Flutter feedback is currently an in-memory UI and does not call the APK's claim lookup or FHIR `Communication` endpoint.
3. Claims list/history is not connected to the APK's `GetClaims` query.
4. Claim catalogue loading does not iterate all GraphQL pages. This is a material risk for a facility with about 30,000 services/items.
5. Control-number allocation, premium creation/receipt validation, renewal download/delete, and policy photo download contracts are absent.
6. PAL claim fields and complex service/item package children used by the Claims APK are absent from Flutter claim submission.

No Flutter source or configuration was changed as part of this audit.

## Artifacts examined

| App | APK | Package | Version |
| --- | --- | --- | --- |
| Claims CSU | `claims-csu-test-2.4.5.apk` | `org.openimis.imisclaims.csuDev` | `2.4.5` (code 4) |
| Policies CSU | `policies-csu-test-2.4.5.apk` | `org.openimis.imispolicies.csuDev` | `2.4.5` (code 22) |
| Policies VIH | `policies-vih-test-2.4.2.apk` | `org.openimis.imispolicies.csuVIHDev` | `2.4.2` (code 11) |

The APKs are test/debug variants. Their configured host is:

```text
https://test-csuapps.minsante.cm/
```

Production hostname selection must be confirmed by the client. Flutter correctly supports a configurable base URL and should not hard-code this test host.

## Common URL patterns

| Protocol | Method and pattern | Authentication / headers | Used for |
| --- | --- | --- | --- |
| FHIR R4 | `POST /api/api_fhir_r4/login/` | JSON; no existing token | Login |
| FHIR R4 | `{METHOD} /api/api_fhir_r4/{resource}/` | `Authorization: bearer {JWT}`, `Content-Type: application/json` | Claims resources, practitioners, diagnoses, feedback |
| GraphQL | `POST /api/graphql` | Bearer JWT; JSON body `{query, variables}` | Most claim and policy business operations |
| Tools REST | `GET /api/tools/extracts/download_master_data` | Bearer JWT | Master-data ZIP |
| Legacy REST | `{METHOD} /rest/api/{operation}` | Bearer JWT, `api-version: 3`, JSON | Commissions and control/payment operations |
| Image REST | `GET /Images/Updated/{value}` | Bearer JWT | Updated insuree photograph |

Login body:

```json
{
  "username": "<login>",
  "password": "<password>"
}
```

The APK FHIR pagination parameter is `page-offset`, and its Java helper sends `page-offset = zeroBasedPage + 1`. GraphQL list queries instead use `offset` and return `pageInfo.hasNextPage` plus `pageInfo.endCursor`.

## Claims CSU API contract

All GraphQL operations below are sent to `POST /api/graphql`.

| Operation | Variables / parameters | Main purpose | Flutter status |
| --- | --- | --- | --- |
| `CheckMutation` | `clientMutationId: String` | Poll `mutationLogs`, ordered by newest request | **Compatible** for claim/policy mutation polling |
| `CreateClaim` | `input: CreateClaimMutationInput!` | Submit a mobile claim | **Mostly compatible**; gaps listed below |
| `GetClaims` | `claim_administrator_code`, `status_claim`, `visit_date_from`, `visit_date_to`, `processed_date_from`, `processed_date_to` | Claim list/history and filtering | **Missing**; Flutter list is not backed by this contract |
| `ValidateClaimCode` | `claimCode: String!` | Server validation of claim code | **Missing** as a pre-check; mutation errors remain authoritative |
| `GetClaimAdmins` | `offset: Int` | Claim administrators, facilities and programs | **Partial**; Flutter uses FHIR Practitioner lookup |
| `GetHealthFacility` | `offset: Int` | Health facilities | **Not independently implemented** |
| `GetDiagnosis` | `offset: Int` | Diagnoses | **Partial**; first page only in Flutter |
| `GetServices` | `offset: Int`, `hfId: ID` | Facility/unattached medical services | **Partial**; query exists but all-page loading is not implemented |
| `GetMedications` | `offset: Int` | Medical items | **Partial**; all-page loading is not implemented |
| `GetPaymentList` | `claim_administrator_code: String` | Facility service and item price lists | **Compatible in core setup flow** |
| `GetPrograms` | `first: Int` (APK sends 10) | Programs | **Compatible in core setup flow** |
| `GetInsuree` / `Inquire` | `chfId: String` | Insuree lookup with `ignoreLocation: true` | **Different query**; Flutter uses `insureeProfile`, server support must be confirmed |
| `ChequeImportLine` | `chequeImportLineCode: String` | Retrieve cheque code and status | **Missing** as a live query; Flutter relies on downloaded data/create error |
| `GetControls` | none | Control data | **Not found in Flutter** |

### CreateClaim fields actually populated by the APK

Top-level fields:

```text
clientMutationId, clientMutationLabel, code, insureeId, adminId,
dateFrom, dateTo, icdId, dateClaimed, healthFacilityId, program,
source="MOB", visitType
```

For programme `PAL`, it also sends:

```text
testNumber, tdr
```

Service entry:

```text
serviceId, priceAsked, qtyProvided, serviceServiceSet, serviceItemSet, status=1
```

Item entry:

```text
itemId, priceAsked, qtyProvided, status=1
```

Complex/package children:

```text
subservice: subServiceCode, qtyAsked, priceAsked, qtyProvided
subitem:    subItemCode, qtyAsked, priceAsked, qtyProvided
```

Flutter sends the primary claim, service and item fields and `source: MOB`. It does not currently reproduce PAL `testNumber`/`tdr` or package child fields.

### Claims FHIR endpoints

| Method | URL | Parameters/body | Flutter status |
| --- | --- | --- | --- |
| `GET` | `/api/api_fhir_r4/Practitioner/` | `resourceType=ca`, `page-offset=N` | **Compatible variant**; Flutter also uses `identifier={code}` |
| `GET` | `/api/api_fhir_r4/ActivityDefinition/` | `page-offset=N` | **Not used** |
| `GET` | `/api/api_fhir_r4/CodeSystem/diagnosis/` | none | **Implemented** |
| `GET` | `/api/api_fhir_r4/Medication/` | `page-offset=N` | **Not used by current GraphQL setup** |
| `POST` | `/api/api_fhir_r4/Claim/` | FHIR Claim JSON | Legacy APK route; Flutter's current primary submit path is GraphQL |

## Policies CSU and VIH API contract

### GraphQL enrolment and policy operations

| Operation | Main input used by APK | Flutter status |
| --- | --- | --- |
| `CreateFamily` | Location/type/poverty/address/confirmation/offline fields plus head insuree | **Implemented in core enrolment flow** |
| `UpdateFamily` | Existing family UUID and editable family/head fields | **Implemented** |
| `CreateInsuree` | CHFID, family, identity, demographic, contact, facility, location, geolocation and base64 photo | **Implemented in core flow; verify every optional field** |
| `UpdateInsuree` | Existing insuree UUID plus editable member fields | **Implemented** |
| `CreatePolicy` | Family/product/officer, enrol/start/expiry dates and value | **Implemented** |
| `CreatePremium` | `policyUuid`, amount, receipt, pay date/type, photo-fee flag | **Missing** |
| `RenewPolicy` | `input: {uuid}` | **Incompatible**: Flutter sends CHFID/product/payer/receipt/premium to a different `PolicyRenewalInput` shape |
| `DeleteRenewal` | `input: {uuids: [uuid]}` | **Missing** |
| `GetRenewals` | `policyRenewals` | **Missing** |
| `GetFamily` | `headChfId`; `families(headInsuree_ChfId, first:1)` | **Partial/different lookup flow** |
| `GetFamilyPolicies` (CSU) | `familyUuid`; newest/active or last expired, `first:5` | **Not matched exactly** |
| `GetPolicy` (CSU) | `familyUuid`; order by enrol date, `last:1` | **Not matched exactly** |
| `GetInsureeInquire` | `chfId`; `ignoreLocation:true` | **Different Flutter `insureeProfile` contract** |
| `GetSnapshotPolicies` | `officerCode`, `date`; status aliases 1/2/4/8/16 | **Implemented** |
| `GetCumulativePolicies` | `officerCode`, `from`, `to`; stage `n`/`r` and statuses | **Implemented** |
| Feedback claims | `officerCode`; claims with `feedbackStatus:4` | **Missing** |
| Feedback report | `officerCode`, `dateFrom`, `dateTo`; `feedbackStatus:8` | **Missing** |

CSU `CreatePolicy` additionally sends:

```text
policyNumber, pregnancyAge
```

The VIH APK does not send those two fields. It marks new HIV beneficiaries with:

```text
newhivuser_XM7dw70J0M3N@gmail.com
```

Flutter contains this marker and the CSU policy-number/pregnancy-age fields.

### Feedback submission

The Policies APK submits:

```text
POST /api/api_fhir_r4/Communication/
```

The FHIR body uses:

```text
resourceType=Communication
status=completed
about.reference=Claim/{claim UUID}
subject.reference=Patient/{patient reference}
subject.identifier.value={CHFID}
payload contentString entries:
  CareRendered, PaymentAsked, DrugPrescribed, DrugReceived, Asessment
```

`Asessment` is misspelled in the APK and must be treated as part of the observed server contract until the backend team confirms otherwise. Flutter's Feedback screen currently records entries only in a process-memory list; it does not sync them.

### Legacy REST operations

Base URL: `/rest/api/`; required header: `api-version: 3`.

| Method and operation | Body fields observed | Flutter status |
| --- | --- | --- |
| `POST policy/commissions` | `enrolment_officer_code`, `month`, `year`, `insrance_product_code`, `payer`, `mode` | **Implemented**; legacy typo preserved |
| `POST GetControlNumbersForEO` | `productCode`, `availableControlNumbers` | **Missing** |
| `POST GetAssignedControlNumbers` | `requests: [...]` | **Missing** |
| `POST GetControlNumber` | Policy/payment JSON payload | **Missing** |
| `POST premium/receipt` | `ReceiptNo`, `CHFID` | **Missing** |
| `POST login` | `userName`, `password` | Legacy fallback exists in APK; current APK login path uses FHIR, so not required unless client confirms fallback support |

Other HTTP routes:

| Method and URL | Purpose | Flutter status |
| --- | --- | --- |
| `GET /api/tools/extracts/download_master_data` | Master-data ZIP | **Implemented** |
| `GET /Images/Updated/{value}` | Updated insuree photo | **Missing** |

## Contract compatibility decisions required

The backend/client team should answer these before implementation is finalized:

1. What are the production, UAT and test base URLs? Is `/api/api_fhir_r4/` intentionally double-prefixed with `api`?
2. Which GraphQL schema/version is authoritative for renewal: APK `renewPolicy(input:{uuid})` or Flutter's current `PolicyRenewalInput` fields?
3. Is `insureeProfile(insureeCHFID: ...)` deployed in Cameroon, or must Flutter use `insurees(chfId: ..., ignoreLocation:true)`?
4. What is the GraphQL page size, and does `offset` mean a page number or a row offset for each catalogue query?
5. For approximately 30,000 services/items, may the app download all records, or must the API provide server search/filtering and incremental sync?
6. Are PAL fields (`testNumber`, `tdr`) and complex package children still required in the unified app?
7. Are all four control-number/payment REST operations still active and supported?
8. Must new Flutter clients preserve the misspelled FHIR payload key `Asessment`?
9. Should VIH keep using the fixed marker email, or will the backend expose an explicit beneficiary/program type?
10. Which permissions are required for master data, each GraphQL operation, feedback, reports, and control-number REST calls?
11. What error payload/status format is guaranteed for GraphQL mutation logs and legacy REST failures?
12. Are the APK GitHub release URLs still the intended update/distribution mechanism for the new unified Flutter app?

## Performance requirement for large catalogues

The Java Claims app pages GraphQL data by repeatedly using `offset` and `pageInfo`. Flutter currently requests the first diagnosis page and does not demonstrate complete pagination for all eligible services/items. A 30,000-entry catalogue should not be rendered as one unvirtualized dropdown.

Before declaring API compatibility, test with a production-shaped dataset and record:

- total records returned for the authenticated facility and programme;
- page size and number of requests;
- master-data ZIP size, download/unzip/parse time and peak memory;
- local persistence size and sync duration;
- search latency after typing each query;
- time to open a selector and scroll results;
- offline behavior and restart behavior;
- whether prices and facility/program filters remain correct across every page.

Recommended acceptance target: paginated or locally indexed search with a virtualized result list, rather than loading 30,000 widgets into a dropdown. Exact timing/memory limits require client device specifications.

## Security observations

The reviewed APKs contain code paths using permissive TLS trust/hostname verification, and they are test/debug builds. This behavior must **not** be copied into Flutter. Flutter should retain normal certificate and hostname validation. The client must provide a valid certificate chain for every configured environment.

The APKs also query GitHub release endpoints for application updates. These URLs are operational distribution dependencies, not CSU backend APIs:

```text
https://api.github.com/repos/mngoe/claims_android_app_java/releases
https://api.github.com/repos/mngoe/policies_android_app_java/releases
```

## Recommended implementation order after client confirmation

1. Confirm environments, GraphQL schema, pagination semantics, and the 30,000-record strategy.
2. Correct policy renewal and implement premium/renewal mutation-log handling.
3. Implement feedback claim retrieval, FHIR Communication submission, and feedback reports.
4. Connect claim history/filtering and complete catalogue pagination/indexed search.
5. Add PAL/package claim fields if confirmed in scope.
6. Add control-number, receipt-validation, and photo routes if confirmed active.
7. Add contract tests for exact paths, headers, variables, legacy spellings, pagination and error payloads.

## Evidence limitation

This is a static reverse-engineering and source comparison. No authenticated requests were sent to the Cameroon server, so it documents what the APKs attempt to call—not proof that every endpoint is presently deployed or that the current server schema accepts it. That validation requires test credentials, representative roles, and an approved test environment.
