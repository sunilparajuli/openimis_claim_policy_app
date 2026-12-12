# Cameroon APK parity audit (Claims CSU, Policies CSU, Policies VIH)

Date: 2026-11-25. Rule: **the shipped APKs are the specification.** Flutter is
the single app replacing all three; where behaviour differs, copy the APK.

| App | APK | Readable source (logic only) |
|---|---|---|
| Claims CSU | `claims-csu-test-2.4.5.apk` | `mngoe/claims_android_app_java` @ `main-csu` (7f16552) |
| Policies CSU | `policies-csu-test-2.4.5.apk` | `mngoe/policies_android_app_java` @ `main-csu` (57b1539) |
| Policies VIH | `policies-vih-test-2.4.2.apk` | `mngoe/policies_android_app_java` @ `main-csu-vih` (0cdd236) |

APKs live in `~/openimis/cameroon/apps/`. Where source and APK disagree the
APK wins (e.g. source has `GetConfigs` + MPI 12–20 / cheque 6 length checks;
APK 2.4.5 does not). See also `CAMEROON_APK_URL_AND_API_CONTRACT.md`.

---

## 1. Claims CSU 2.4.5

### Screens
- **Main**: drawer Home, Enquire, Map Services, Map Items, Refresh mapping,
  Claims, Reports, Synchronize, Retrieve, About, Quit, Login/Logout, Change
  language. Dashboard = Accepted/Rejected/Pending counts from local SQLite.
  Startup: `GetControls` → `GetClaimAdmins` → claim-admin code dialog
  (validated against local admins) → services/items/price list download.
- **Claim form** (`ClaimActivity`): HF code + Claim Admin (max 8, prefilled);
  insuree number (max 20, only non-empty check); Start/End date pickers
  (End ≤ today, Start ≤ End); Programme (only programmes common to HF and
  admin); PAL-only `testNumber` + TDR radio Positive/Negative (both required
  for PAL); claim code = locked prefix `HF.YEAR.PROG.` + suffix ≤ 7 chars
  (Chèque Santé: the prefix box is the editable cheque number); Diagnosis +
  Diagnosis 1–4 (local lookup, 1–4 not sent); Visit type E/R/O, required, no
  default; add services/items. "Post claim" **saves locally only**; opened
  from listing the claim is read-only with Archive / Delete.
- **Add services / items**: quantity + editable amount; package type;
  sub-services / sub-items with quantities.
- **Claim listing**: Entered / Accepted / Rejected tabs from local status.
- **Retrieve** (`SearchClaims`): status, visit date from/to, processed date
  from/to → `GetClaims` → Review (Claim/Services/Items tabs) → **Restore**.
- **Synchronize**: Upload claims, per claim `ValidateClaimCode` → `GetInsuree`
  → (Chèque Santé: `ChequeImportLine`, must exist and must **not** be `New`)
  → `CreateClaim` → `CheckMutation` (1.5 s / 600 s). Create claims XML
  (password ZIP `Claims_<admin>_<date>.zip`, password from Settings).
  Download master data, Import master data (`.db3`), Check update.
- **Enquire**: QR, photo, policy/product balances, offline fallback.
- **Reports**: local counts. **Settings**: ZIP password (salted), set default.

### GraphQL (all paged with `offset` unless noted)
`GetControls{control{name usage adjustability}}`, `GetClaimAdmins` (with
`userSet…programSet{idProgram}`), `GetHealthFacility` (`program{idProgram}`),
`GetDiagnosis`, `GetServices(offset,hfId)` (`packagetype serviceserviceSet
servicesLinked careType`), `GetMedications`, `GetPaymentList(code)`,
`GetPrograms(first:10)`, `ValidateClaimCode(claimCode)`, `GetInsuree`,
`ChequeImportLine`, `CreateClaim` (`clientMutationId clientMutationLabel code
insureeId adminId dateFrom dateTo icdId dateClaimed healthFacilityId program
source:"MOB" visitType services items [testNumber tdr]`, services carry
`serviceServiceSet:[{subServiceCode qtyAsked priceAsked qtyProvided}]`, items
`serviceItemSet`; **no guaranteeId**), `CheckMutation`, `GetClaims(admin_Code,
status, dateClaimed_Gte/Lte, dateProcessed_Gte/Lte)`, `GetInsureeInquire`.

### Gaps (Flutter at audit time)
1. Claim code `C#######` + `guaranteeId` instead of `HF.YEAR.PROG.<suffix>` /
   `<cheque><suffix>`.
2. Start/End dates fixed, no validation.
3. PAL `testNumber`/`tdr` missing.
4. No `ValidateClaimCode` / `ChequeImportLine` pre-upload checks.
5. No sub-services/sub-items, amounts not editable.
6. Diagnoses/services/items load one page only; programmes not filtered to
   HF ∩ admin; no `GetControls`.
7. No listing, Retrieve/`GetClaims`, Review/Restore, Archive/Delete.
8. Enquiry uses `insureeProfile` instead of `GetInsureeInquire`; no offline cache.
9. Visit type defaults to Emergency; Flutter MPI/cheque length limits stricter
   than APK; no ZIP password setting; mapping read-only; no `.db3` import;
   dashboard counts not wired.

---

## 2. Policies CSU 2.4.5

Most forms are WebView HTML/JS (`assets/pages/*.html|js`), logic in
`ClientAndroidInterface`.

### Screens
- **Startup**: enrolment officer code prompt validated against `tblOfficer`.
- **Home**: local counts of families, insurees, policies, premiums + sum.
- **Enquire**: `GetInsureeInquire` (`insurees(chfId, ignoreLocation:true)`),
  photo, policies, limits.
- **Acquire**: CHFID (+QR) + photo saved locally
  (`CHFID_officer_date_lat_lon.jpg`, JPEG q40, 400 px); not uploaded.
- **Enrolment**: Family → FamilyAndInsurees → Insuree → FamilyPolicies →
  Policy → PolicyPremium → Premium; edit/delete everywhere.
  - Family: Region→District→Ward→Village cascade, all required. Poverty,
    confirmation, group type, ethnicity, address, SMS hidden.
  - Insuree: only `txtInsuranceNumber` (required, max 30, **digits only**,
    unique locally, QR) and `ddlRelationship` (members). All else hidden.
    `ExceedMemberCount` threshold.
  - Policy: Enrol date (required, filters products); product list
    `getCSUProducts` = officer region/district + date, VIH-programme products
    removed **except `CSU-UF`**; start/expiry computed by `getPolicyPeriod`
    (cycles, insurance period; start disabled when HasCycle); value computed
    by `getPolicyValue`; officer = logged officer; Chèque Santé: policy
    number checked against `tblCheque` (reject used/cancelled/unknown) +
    pregnancy age 1–42; age limits against **server** DOB, expiry capped.
  - Premium: payer (optional, not sent), photo-fee category, amount
    (required), receipt (required, unique locally), pay date, pay type C/M/B.
- **Modify family** (`Search.html`): download family + members + photos
  (`GetFamily`, `GET Images/Updated/{name}`); refuse if already local.
- **Renewal**: list via `GetRenewals`; form Officer, CHFID, Receipt,
  ProductCode, Amount, Payer, Discontinue; receipt checked by
  `POST rest/api/premium/receipt {ReceiptNo, CHFID}`; "upload" and
  "discontinue" only call `deletePolicyRenewals(uuids)`. `RenewPolicy` is
  never called.
- **Reports**: Snapshot, Cumulative indicators.
- **Sync**: upload enrolments/renewals/feedbacks, XML export, download
  master data (offline fallback), check update.
- **Settings**: RAR password save/reset, export/clear logs.
- Hidden in this build: payment, control numbers, bulk CN, commissions,
  feedback.

### Upload flow (`uploadEnrols`)
`GetFamily(headChfId)` → 404 ⇒ error -7 (family must exist; **families and
insurees are never created**) → age check vs server DOB (-9/-10) → cap
expiry → `CreatePolicy` → `GetPolicy(last:1)` → `CreatePremium(policyUuid,
amount, receipt, payDate, payType, isPhotoFee)`.

### Gaps
1. Flutter refuses existing heads and creates families/insurees — inverse of
   the APK.
2. No premium form / `CreatePremium`.
3. Officer code never stored (reports send empty `officerCode`).
4. Policy maths: no enrol date, manual start/expiry/value, product filter,
   `CSU-UF` dropped.
5. Insuree form requires names/gender/DOB/phone/photo; no digits-only /
   local-uniqueness rule; family uses flat location list.
6. Renewals: Flutter `PolicyRenewalInput` mutation matches nothing in the APK.
7. Enquiry `insureeProfile` vs `insurees(chfId, ignoreLocation:true)`; no
   `Images/Updated` photo fetch.
8. Missing: Modify family, Acquire, Home counts, `controls`, XML export,
   RAR password, logs.

---

## 3. Policies VIH 2.4.2 (differences from CSU)

| Area | VIH | Flutter at audit |
|---|---|---|
| Products | `getVIHProducts`: programme **Name == "VIH"**, excluding `CSU-UF` | keyed on `programCode == 'VIH'`, no `CSU-UF` rule |
| Number rule | all-digit number **rejected** (`InvalidTarvCode`) | head OK, member dialog not checked |
| Anonymous beneficiary | last/other names + photo hidden; stored as `" "` | names required, photo offered |
| DOB, gender | visible, required | present |
| Upload markers | `cardIssued:false`, marker email, labels "Create beneficiary"/"Create Insuree"/"Update Insuree" | present |
| Upload flow | `FetchFamily(head)`; exists ⇒ add policies; 404 ⇒ create family, update/create each member (`GetInsureeInquire` with `uuid`), then policies, then `CreatePremium` | refuses existing head; skips existing members; no premium |
| QR scan | on Insuree, Acquire, Renewal, Enquire | enquiry only |
| Edit | any beneficiary | only ones carrying marker email |

Version-skew only (not VIH rules): no age-limit checks, no FAGEP check, no
check-update / cheque import / `GetFamilyPolicies` in 2.4.2.

---

## Unverified server facts
- Whether Cameroon server exposes `insureeProfile` (APKs never use it).
- VIH programme `code` value (APK matches on name).
- Whether the server still accepts `guaranteeId` on claims.
