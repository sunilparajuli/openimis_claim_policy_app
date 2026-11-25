# CSU unified mobile app session memory

Last updated: 2026-11-18

## Objective

Build one Flutter application that combines the openIMIS Cameroon Claims,
Policies CSU, Policies HIV, and Insuree Enquiry workflows. The consolidated
requirements are in `~/Downloads/features` (21 feature files, 344 scenarios).
Use the client Java repositories and the local openIMIS backend modules as
behavior/API references, but keep the consolidated specification authoritative.

Reference implementations reviewed:

- `openimis/claims_android_app_java`
- `openimis/policies_android_app_java`
- client forks and branches under `github.com/mngoe`, especially `main-csu`,
  `main-csu-vih`, and the Cameroon Claims implementation
- local backend tree under `~/openimis/vite-be/modules`

## Repository and release state

- Workspace: `/Users/hisoka/flutter_apps/flutter_riverpod_template`
- Active branch: `csu-unified-app`
- Remote: `https://github.com/sunilparajuli/openimis_claim_policy_app.git`
- Latest commit: `4742b3d` (`Publish APKs for CSU release tags`)
- Main implementation commit: `a2e0871`
- Household UI redesign commit: `9dd38b3`
- Current release tag: `csu-1`
- Earlier implementation tag: `csu-tag`
- CI now publishes GitHub Releases for both `v*` and `csu-*` tags.
- GitHub Actions run for `csu-1` reported both jobs successful:
  `Verify and build release APK` and `Publish tagged GitHub release`.
- Release assets are split APKs for `arm64-v8a`, `armeabi-v7a`, and `x86_64`.
- Android release APKs currently use debug signing and are installable test
  builds, not Play Store builds. A protected upload keystore is still needed.

Do not commit these local/generated files unless explicitly required:

- `.vscode/settings.json`
- `docs/features/~$CSU_Mobile_Feature_Gap_Matrix.xlsx`
- `ios/**/xcshareddata/swiftpm/`

## User preferences

- Do not launch or run an iOS Simulator unless the user explicitly reverses
  this instruction.
- Continue implementation autonomously when requirements are clear.
- Keep unclear requirements documented instead of guessing business rules.
- Do not commit or push unless the user asks. The user has explicitly approved
  the existing CSU commits, pushes, tags, and release workflow changes.

## Implemented CSU foundation

- Authenticated master-data ZIP download from the CSU tools endpoint.
- `MasterData.txt` extraction and JSON parsing outside the UI isolate.
- All documented master-data sections are accepted and unknown fields retained.
- Original ZIP is cached atomically for offline startup.
- Frontend `ModuleConfiguration` supplies MPI and cheque limits.
- Phone locale selects French or English; unsupported languages use English.
- MPI/CHFID normalization removes safe boundary whitespace/invisible characters
  and rejects ambiguous embedded invisible characters.
- Unified home workspace exposes Claims, Policies CSU, Policies HIV, and
  Enquiry based on downloaded capabilities.

## Claims implementation

- Claim Admin validation uses the Java FHIR practitioner contract.
- Facility diagnoses, services, items, prices, programmes, and mappings are
  downloaded and retained locally.
- The complete Claim Admin catalogue is persisted atomically and restored
  offline for the same administrator.
- Performance is covered with 30,000 services plus 30,000 medical items.
- Large autocomplete lists require search input and cap rendered results.
- Claim programme is mandatory.
- Services/items are filtered by selected programme and facility eligibility,
  while records attached to no facility remain eligible.
- Diagnosis and programme codes must exist in local master data.
- Chèque Santé claims require a cheque number and enforce configured minimum
  length; the value is sent as `guaranteeId`.
- Claims are submitted with the CSU `createClaim` GraphQL contract and
  `source: MOB`.
- MutationLog numeric states are polled: 0 pending, 1 error, 2 success.
- Duplicate failures are reported as claim-creation errors and preserve backend
  detail; the legacy policy error wording is not used.
- SQLite stores claim details, services/items, status history, and messages.
- Pending claims can be selected individually or with Select All for upload.
- Successful and failed counts reflect actual per-claim outcomes.
- Selected claims can be exported as one legacy XML file per claim in an
  AES-256 protected ZIP and shared through the native share sheet.
- XML password comes only from the build-time `CLAIMS_ARCHIVE_PASSWORD`; export
  refuses to create an unprotected archive.

Important remaining Claims UI work:

- `ClaimsListingPage` shows hard-coded `_demoClaims` only when
  `DATA_MODE=demo`; in live mode it is empty.
- Replace that page with the Java-style SQLite/status-history listing so Entered,
  Accepted, Rejected, Error, Exported, and Archived records are real local data.

## Policies CSU and HIV implementation

- Typed GraphQL contracts cover family, insuree, policy, and insuree update.
- CSU and HIV open distinct master-data-backed workflows.
- New enrolments are persisted in SQLite and survive app restarts.
- Household heads and dependents support camera/gallery photos; compressed
  Base64 photo data is retained offline and included during synchronization.
- Synchronization order is family, members, then policies.
- MutationLog is polled and retry safety checks existing families/policies.
- Family dependents use downloaded relationship and gender identifiers.
- Duplicate MPI values inside a household are rejected.
- Product `minAge`/`maxAge` rules are validated offline; zero means unlimited.
- Policy expiry is capped at the beneficiary's limiting birthday.
- Chèque Santé pregnancy week 1-42 is mandatory and sent as `pregnancyAge`.
- Cheque status is case-sensitive: only `New` is accepted; Used and unknown
  cheques show the specified business messages.
- Duplicate locally queued cheque numbers are rejected.
- HIV enrolment includes the legacy HIV marker and rejects all-numeric MPIs.
- Existing HIV beneficiaries can be found, verified, edited for DOB/gender,
  queued offline, and synchronized with `updateInsuree`.
- The New CSU Household form is now a full-screen page, not a bottom sheet.
  It has Household head, Household details, and Policy sections; soft rounded
  borderless inputs; and keyboard-safe persistent Cancel/Save actions.

## Enquiry, QR, errors, and diagnostics

- Real camera QR scanning uses the raw MPI/CHFID format from the Java apps.
- A valid scan normalizes the identifier and starts enquiry automatically.
- Server failures use the specified generic translated message while GraphQL
  business errors retain their detailed messages.
- Production supports GlitchTip through the Sentry-compatible SDK.
- `GLITCHTIP_DSN` is build-time only; release/environment/workflow tags are set
  and default PII collection is disabled.
- No production DSN, archive password, API token, or signing key is committed.

## Java offline behavior used as reference

The Java Claims app is offline-first, not a fake-list architecture:

1. Claims and child rows are written to SQLite through `SQLHandler`.
2. `tblClaimUploadStatus` stores Entered, Accepted, Rejected, Error, Exported,
   and Archived history.
3. `getAllPendingClaims()` selects claims without a final successful state.
4. `SynchronizeService` uploads each pending claim and records its outcome.
5. Failed claims remain retryable.
6. The alternate offline path writes claim XML files into a protected ZIP.

The Java Policies app also stores families, insurees, policies, premiums, and
master data in SQLite, then uploads complete enrolments in dependency order.

## Documentation produced

The feature documentation is under `docs/features/`, including:

- `ADDED_FEATURES.md`
- `UNCLEAR_FEATURES.md`
- `CSU_Mobile_Feature_Gap_Matrix.xlsx`
- `CSU_FULL_GHERKIN_COVERAGE.xlsx`
- `CSU_Features_and_APIs_Simple.xlsx`
- `CSU_Mobile_Features_Client_Status.xlsx`
- `RFC_CSU_UNIFIED_MOBILE_APP_FEATURE_COVERAGE.md`
- `RFC_CSU_UNIFIED_MOBILE_APP_FEATURE_COVERAGE.docx`
- Java Claims and Policies branch audits

Generation utilities are under `tool/`.

## Verified state

- Full Flutter suite last completed with 142 passing tests and 15 intentional
  platform-channel skips.
- Static analysis completed with no issues.
- The redesigned policy screen has 9 passing focused UI tests, including
  keyboard-safe bottom actions.
- The 60,000-entry claim catalogue cache round-trip test passes.
- XML archive tests verify correct-password extraction, wrong-password failure,
  XML structure, and escaping.
- No iOS Simulator was used for the recent work.

Recommended commands:

```bash
/Users/hisoka/sdks/flutter_arm-3.47.2/bin/flutter analyze
/Users/hisoka/sdks/flutter_arm-3.47.2/bin/flutter test
/Users/hisoka/sdks/flutter_arm-3.47.2/bin/flutter build apk \
  --release --split-per-abi --flavor prod -t lib/main/main_prod.dart
```

## Genuine blockers requiring client/backend input

Do not invent these rules:

1. Chèque Santé product routing by pregnancy age (`#37815`): pregnancy ranges
   and corresponding product codes are missing.
2. Dedicated transport tariff (`#35617`): departure/arrival model, seasons,
   transport modes, tariff API, and offline rules are missing.
3. Temporary-to-final MPI reconciliation (`#28689` and related): identifier
   format, linkage API, conflict rules, and local rewrite behavior are missing.
4. Production acceptance requires a real CSU backend/test account and master
   data, an XML import endpoint, `CLAIMS_ARCHIVE_PASSWORD`, and `GLITCHTIP_DSN`.
5. Play Store publication requires the client's upload keystore and store
   credentials.

## Recommended next implementation order

1. Replace demo-only Claims Listing data with SQLite claim/status history.
2. Add repository and widget tests for every listing status and search filter.
3. Validate `csu-1` APK installation and live backend login on an Android test
   device or emulator when requested.
4. Perform production XML import and GlitchTip acceptance when client secrets
   and endpoints are available.
5. Implement the three blocked product features only after their contracts are
   supplied and recorded in `docs/features/UNCLEAR_FEATURES.md`.
