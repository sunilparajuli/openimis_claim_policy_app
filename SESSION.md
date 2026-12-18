# CSU unified mobile app session memory

Last updated: 2026-12-17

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
- Latest commit: `d003828` (`Fix live CSU server sync and claim upload`)
- APK parity commit: `7d91bed` (Claims CSU 2.4.5, Policies CSU 2.4.5 and
  Policies VIH 2.4.2 copied as-is)
- Main implementation commit: `a2e0871`
- Household UI redesign commit: `9dd38b3`
- Current release tag: `csu-3` (earlier: `csu-2`, `csu-1`, `csu-tag`)
- Uncommitted work since `csu-3` is listed in "Session 2026-12-17" below.
- CI now publishes GitHub Releases for both `v*` and `csu-*` tags.
- GitHub Actions run for `csu-1` reported both jobs successful:
  `Verify and build release APK` and `Publish tagged GitHub release`.
- Release assets are split APKs for `arm64-v8a`, `armeabi-v7a`, and `x86_64`.
- Android release APKs currently use debug signing and are installable test
  builds, not Play Store builds. A protected upload keystore is still needed.

Do not commit these local/generated files unless explicitly required:

- `.vscode/settings.json`
- `docs/features/~$CSU_Mobile_Feature_Gap_Matrix.xlsx`
- `ios/**/xcshareddata/swiftpm/` and `macos/**/xcshareddata/swiftpm/`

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
- Large autocomplete lists require search input. The claim service and item
  pickers show every match (lazy list) and list entries as soon as the field
  is focused, before typing; other pickers
  still cap rendered results.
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

## Session 2026-12-17 (uncommitted)

`flutter analyze` clean; `flutter test` 235 passed, 15 skipped. Not yet
checked on a device.

### Biometric login survives logout and session expiry

- Cause: a 401 or session expiry called `clearAll()`, which wiped the whole
  secure storage, including `biometric_enabled`, so the fingerprint button
  under Login disappeared.
- `SecureStorageService.clearSession()` removes only session keys (token,
  user, Claim Admin, officer code) and keeps device keys: biometric flag,
  setup-offered flag, biometric credentials and `display_currency`.
  `AuthInterceptor` and `UserSessionNotifier.expire()` (used by
  `MyApp._handleSessionExpiration`) call it. `clearAll()` is still used for a
  full logout with biometrics off and for account deletion.
- The FHIR login JWT expires and has no refresh token, so biometric login
  now stores username + password in secure storage (Android Keystore / iOS
  Keychain) and signs in again after the fingerprint check to get a fresh
  token. Offline, it falls back to the saved session. A wrong or changed
  password shows "Login Failed"; one normal login updates it. Turning
  biometrics off deletes the saved credentials.
- Devices that already lost the flag must log in with the password once and
  enable biometrics again.

### Profile page

- Header shows the username only (email removed).
- Notifications switch removed (it was a placeholder).
- Added a Biometric Login switch (`BiometricLoginCard`) and the display
  Currency dropdown (`CurrencyField`), shared with the Settings page in
  `lib/feature/settings/views/widgets/`. Turning biometrics on outside the
  login page asks for the password once (not checked against the server).

### Claims service/item pickers

- The Add Service / Add Item sheets showed at most 50 matches, so services
  and items present in the APK seemed missing. They now show every match
  (`AppAutocompleteField.maxResults: null`).
- Loading and filtering already match Claims `main-csu`: `GetServices`
  filtered by the Claim Admin's facility, `GetMedications` unfiltered, both
  paged by offset +100; the picker lists only rows whose `idProgram` equals
  the selected programme (rows without a programme never show).
- If something is still missing, re-download master data (an older cache may
  be in use), then compare the service code against `GetServices` for that
  facility.

### Master data is downloaded once, then synced manually

- "Checking for updates" ran a full Claims download (all Claim Admins, then
  diagnoses, services and items, 100 per page) each time Claims opened after
  a login. `login()` started a session without the saved Claim Admin, and
  session expiry deleted it, so the setup sheet opened and always downloaded.
- Now the Claim Admin set-up (`claim_admin_*`, `health_facility_*`,
  `claim_admin_user`) survives session expiry and is restored on login for the
  same user; a different user starts without one. `ClaimSetupRepository
  .initialize()` uses the catalogue saved for that code (JSON file in app
  support, `ClaimMasterDataCache`) and only downloads when nothing is saved or
  `refresh: true`.
- Home no longer downloads the Policies master data ZIP on every open; it
  downloads only when nothing is cached.
- Manual sync: drawer "Download master data" refreshes the Policies ZIP and,
  if a Claim Admin is set up, the Claims catalogue. The workspace panel sync
  button and the offline claims sheet download button still work.

### Button and form UI

- Theme: filled, outlined and text buttons share one size (min height 44,
  padding 16 x 10, 14 px text, radius 14, elevation 2), so paired buttons
  match and are slightly smaller than before.
- Insuree enquiry: Scan QR and Verify are both primary buttons of equal width,
  pinned in a bottom action bar.
- Claim form: Back and Continue split the row equally with arrow icons (Back
  on the left). The Review step shows its fields in a grid: two columns on
  phones, three at 600 px and wider.
- Claim form details step: Health Facility Code + Claim Admin and Start + End
  date in two columns; Insurance No full width. A locked prefix is shown in
  front of the full-width Claim Code (with a "Prefix is locked" note);
  Chèque Santé keeps Cheque Number + Claim Code side by side. Stepper content
  padding reduced from 60/24 to 44/12 with 8 on top so the first field's
  label is not clipped.

### Policy renewal on the test server

- The live `test-csuapps.minsante.cm` schema has no `policyRenewals` query or
  `deletePolicyRenewals` mutation (also absent from `mngoe/openimis-be-policy_py`
  `test-csu` and `main-csu`). The APK `GetRenewals` fails there with
  `Cannot query field "policyRenewals"`; the Policies APKs hit the same error.
- The renewal page now shows "No renewals from this server" instead of the raw
  API error (`PolicyRenewalsUnavailable`), and the unlisted renewal form still
  opens. Sending renewals needs the renewal API on the backend: ask the
  client/backend team.
- Saved renewals (offline queue) were not listed anywhere; only the enrolment
  page's Synchronize sent them. The renewal page now lists them under "Saved
  on this device" with status (Pending / Error + message) and its own
  Synchronize button.
- Delete before sync: each saved renewal has a delete button (confirmation
  sheet; a listed renewal then shows in the server list again), and each
  claim in the claims Synchronize sheet has a delete button (same
  confirmation as Delete Claim in the claim form). Households already had one.
- Also seen in the log: `GET rest/api/policy/commissions` returns 404 on this
  server.

### CSU / HIV enrolment sync

- The Sync button moved from the app bar to a "Sync (n)" button on the left
  edge, with "Enrol Family" on the right edge (n = households not yet sent);
  both shrink to fit on narrow screens.
- "Member with this Insuree number does not exist." on a CSU household is the
  APK rule, not a bug: CSU upload only adds policies to a household whose head
  already exists on the server (`familyForHead`); it never creates families or
  insurees. The household must be registered on the server first (HIV upload
  does create families).

### French translation pass

- Every `context.tr` / `trArgs` / `trMessage` literal now has a French entry
  (audit: 0 missing).
- New helpers in `app_localizations.dart`: `trArgs('… {count} …', {...})` for
  text with values, and `trMessage(...)` which strips `FormatException:` /
  `Exception:` / `Bad state:` and translates whole or line by line.
- Keys with `{name}` placeholders are also matched as templates, so messages
  built in repositories ("Error while creating policy for beneficiary '123'",
  "No insuree found for MPI 99.") translate without changing the repository.
- Shared widgets translate what they are given: feedback dialog/snackbar,
  `AppErrorMessage`, `AppEmptyState`, `AppStatusBadge`, `AppSectionHeader`,
  `showAppConfirmationSheet`, autocomplete "no results".
- `ApiError.toString()` returns `userMessage`, so screens that show `'$error'`
  display a readable, translated message instead of `ApiError(type: …)`.
- The fingerprint system prompt text is translated (`authenticate(reason:)`).
- Still English by design: data from the server (programme, product, service
  names) and the home page's built-in bilingual texts are unchanged.

### Splash screen

- Android launch window and Android 12+ system splash use the brand blue
  (`res/values/colors.xml` `splash_background`, `values-v31` /
  `values-night-v31` `LaunchTheme`) instead of white/black, so they flow into
  the Flutter splash. Needs a full rebuild, not a hot restart.
- `SplashPage`: animated blue gradient with drifting shapes, logo that pops in
  with a pulsing ring, "openIMIS" + tagline, Claims / Policies / Enquiry chips,
  progress bar with status ("Preparing your workspace…" then "Restoring your
  session…"), "Powered by openIMIS • Version x". Shown at least 2.2 s;
  respects the system "remove animations" setting. Test:
  `test/unit/splash_page_test.dart`.

### Onboarding slides

- The empty picture (the small `openimis-logo.json` Lottie) is replaced by a
  card with a cursive health-insurance line per slide (EN/FR) in the
  bundled Dancing Script font (`assets/fonts/DancingScript-Variable.ttf`,
  SIL OFL 1.1, licence in `assets/licenses/` and registered with
  `LicenseRegistry`). Slide 1 shows `assets/onboarding_images/medical_kit.png`
  above the line; the others show their icon. Lines are set in
  `onboarding_config.dart` (`tagline`, `icon`, `accentColor`, `imageAsset`).
- `medical_kit.png` is 4096 px / 5 MB; it is decoded at 450 px but still adds
  5 MB to the APK. A 1024 px copy would be enough.

### Programmes on the test CSU server

`program(first: 10)` on `test-csuapps.minsante.cm` returns 7 programmes:

| idProgram | code | name |
|---|---|---|
| 1 | VIH | VIH |
| 2 | CTB | Tuberculose |
| 3 | CDY | Hemodialyse |
| 4 | CCS | Chèque Santé |
| 5 | CON | Consultations (enfant - de 5 ans) |
| 1004 | DNB | Declaration naissance |
| 1005 | CTA | Hépatite virale |

How the APKs (and this app) use them:

- Claims: the programme list is facility programmes ∩ Claim Admin user
  programmes. The claim prefix is `<HF code>.<year>.<programme code>.`.
  Chèque Santé is detected by name (`Cheque Santé` / `Chèque Santé`), and the
  prefix becomes a typed cheque number. Code `PAL` shows the malaria test
  fields; the test server has no `PAL` programme (only the demo data does).
- Policies CSU/VIH: the programme named `VIH` splits products (CSU app: non-VIH
  products plus `CSU-UF`; VIH app: VIH products except `CSU-UF`). Chèque Santé
  is found by upper-cased name and adds the cheque field.
- Only the first 10 programmes are fetched, as in the APK. More than 10 on the
  server would drop the extras in both apps.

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

- Full Flutter suite last completed with 235 passing tests and 15 intentional
  platform-channel skips (2026-12-17).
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

0. Device-test the 2026-12-17 work (biometric login after logout and after
   session expiry, Profile currency/biometric, full service/item lists), retest
   claim upload on the live server, then commit and tag.

1. Replace demo-only Claims Listing data with SQLite claim/status history.
2. Add repository and widget tests for every listing status and search filter.
3. Validate `csu-1` APK installation and live backend login on an Android test
   device or emulator when requested.
4. Perform production XML import and GlitchTip acceptance when client secrets
   and endpoints are available.
5. Implement the three blocked product features only after their contracts are
   supplied and recorded in `docs/features/UNCLEAR_FEATURES.md`.
