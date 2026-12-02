# Phase 8 Staging Cash E2E closure evidence

Date: 2026-12-02 10:25 UTC

Branch: `test/p8-staging-cash-e2e`

Source commit: `558e1ab6b022bb5f0fd2094d2bc9ed73d1cca5d9`

Environment: Supabase Staging project `jhomdckzclgsxzubwpfq` only. Cash-only test scope. No production changes.

## Results

| Acceptance area | Result | Evidence |
|---|---|---|
| Canonical Rider and Driver History screens | PASS | Both History routes now use the authenticated, role-specific Staging repositories. Exact Trip detail, loading/error/empty states, pagination and financial privacy are implemented. |
| Focused tests | PASS | Flutter 3.41.2: `flutter test --no-pub --reporter expanded test/driver_trip_history_navigation_test.dart test/rider_history_runtime_navigation_test.dart test/rider_canonical_trip_detail_test.dart test/supabase_driver_trip_history_repository_test.dart test/supabase_rider_history_summary_repository_test.dart test/session_route_guards_test.dart` — **72 passed**. Log: ignored `build/phase8-e2e/closure-history-tests.log`. |
| Acceptance APK on phones | PASS | SHA-256 `B6518EB8DB5227DFEF69AAABECB11A3086DCD78B0B47155F8BFF5BD06B565156`; Rider serial `RZ8M83SRX2J`, Samsung SM_A705FN; Driver serial `RZ8N22A1SQL`, Samsung SM_A715F. |
| Preserved completed Trip in Rider/Driver History | PASS | Trip `2fd9293b-1c6f-4833-b5b4-8179a66841b6`, completed v5. Rider detail showed Cash, JOD 5.85, paid and verified receipt. Driver detail omitted Rider financial and receipt fields. This was the prior Trip, not the new test. |
| Live Places and pickup GPS | PASS | Rider query “Abdali Mall” returned Google Places suggestions. Android foreground location permission was granted and current pickup resolved. |
| Server route and authoritative fare | PASS | Live traffic-aware route: 12,876 m / 1,511 s. Staging fare quote was locked at 5,600 fils (JOD 5.60), Cash. |
| New Cash booking | PASS through confirmation | Booking `8a9d2744-a0e3-46f1-a600-f3a68a22cfa2`, quote `98d32922-6ae4-4361-b1ad-08ec0512e2cb`; confirmed with locked Cash fare. |
| Matching offer and Driver acceptance | FAIL | Staging `cash-matching` returned HTTP 200, request `01a23645-461e-726e-a951-a9e6c783e774`, execution 11,090 ms. One offer expired at its 15-second deadline before the Driver accepted it in-app. Driver was on Home rather than offer discovery at dispatch. Final Staging state: booking expired v5, one expired offer, no Trip. |
| Driver GPS before assignment | PASS | Driver explicitly started sharing with granted location access. Staging received 15 recent samples. |
| Trip-linked GPS, new in-app arrival/start/completion | BLOCKED | No new Trip was assigned after the expired offer, so these controls and automatic trip-scoped location handoff were not exercised. |
| New Trip in both History tabs | BLOCKED | No Trip resulted from the new booking. The earlier completed Trip remains the latest completed item. |
| Cash provenance, provider calls | PASS for negative checks | Fresh booking remained Cash, 5,600 fils locked; zero payment rows and zero payment attempts. No Card/Stripe/provider request occurred. |
| Native Android Maps tiles | BLOCKED / separately deferred | The build had Maps disabled and showed the existing unavailable-map fallback. Server-side Places/Routes and GPS worked. No Android-restricted Maps SDK key was available. Repository notes keep native map tile rendering as separate manual acceptance. |

## Build and source

The History changes are committed at `558e1ab` after the earlier approved Driver lifecycle work at `7a04c5c`. The shared debug acceptance APK was built once and installed on both phones. No source changes followed this commit during the physical run. Existing unrelated generated registrant and lockfile modifications were not staged.

## Decision

**Phase 8 is NOT ACCEPTED.** History implementation and focused tests pass. The fresh booking confirmed successfully, but its only matching offer expired before Driver in-app acceptance. Therefore the second Trip, trip-linked GPS handoff, new arrival/start/completion controls, and second completed History entries remain unverified. Native Android Maps tile rendering also remains open as a separate deferred/manual check. The preserved original Trip remains completed and its earlier Cash, receipt, privacy and duplicate-action evidence is unchanged.

Recommended next run: stage the Driver on the canonical offer-discovery screen before tapping “Find a driver” on the Rider. This report does not claim the expired offer was accepted or the second Trip completed.

## Security remediation and physical History pagination — 2026-12-02 11:35 UTC

Run continued from isolated branch `test/p8-staging-cash-e2e`, base HEAD `c98f0d712f328199acd98b74b067598d9396d554`, against Supabase Staging project `jhomdckzclgsxzubwpfq` only. No production operation occurred.

| Check | Result | Evidence |
|---|---|---|
| Debug-only History page-size override | PASS | Added `RIDEX_TEST_HISTORY_PAGE_SIZE`; the override is accepted only when Flutter reports debug mode and the value is 1–20. Profile/release and invalid values resolve to 20. The normal default remains 20. Files: `lib/features/history/history_page_size.dart`, Rider and Driver canonical History screens, and `test/history_page_size_test.dart`. |
| Focused tests | PASS | Flutter 3.41.2: 11 History page-size/navigation tests passed with the default configuration; the page-size override test also passed with `--dart-define=RIDEX_TEST_HISTORY_PAGE_SIZE=1`. No full Flutter suite or analyzer rerun. |
| Debug acceptance APK | PASS | Built once from `lib/main_acceptance.dart` with the existing Staging Cash owner scope, Maps disabled, and page size 1. SHA-256: `09DE7BCB943562282E39CD522D1DA7D6D1886D2CCDE880F7D45E741155410974`. Updated the existing `com.ridex.app` install on both devices with `adb install -r`, preserving local app data. |
| Rider physical History pagination | PASS for second-page load | On Rider `RZ8M83SRX2J` (Samsung SM_A705FN), the authenticated canonical History screen initially showed one completed Cash row and “Load more”. Tapping it appended the second completed row with a distinct timestamp. The screen still offered another page afterward; this run verifies the first next-page load, not exhaustion of every Rider history status. |
| Driver physical History pagination | PASS for second-page load | On Driver `RZ8N22A1SQL` (Samsung SM_A715F), the authenticated canonical History screen initially showed one completed Trip and “Load more”. Tapping it appended the second completed Trip; no next-page control remained. No Trips were created for this check. |
| Physical evidence files | PASS | Before/after screenshots are retained locally under ignored `build/phase8-e2e/pagination/` as `rider-page-1.png`, `rider-page-2.png`, `driver-page-1.png`, and `driver-page-2.png`. They are not staged or committed. |
| Disposable test password rotation | PASS | Official Staging Auth Admin password updates returned HTTP 200 for the Admin `b6d718ce-839b-48dd-900e-23592ebfc138`, Rider `7abfa9bb-6fd3-47bd-ae6c-94bace78b797`, approved Driver `074ca26e-cd84-435f-9e27-55031621845c`, and legacy Staging test user `4cc354b2-9675-415e-b525-2f7a4f74fefd`. Each generated replacement was verified with password grant and the expected user UUID. Passwords remain only in ignored `.env.test-secrets.json`; no password value is recorded here. |
| Exposed legacy service-role credential | PASS | Supabase Management API confirmed the legacy `anon`/`service_role` API keys disabled (`enabled=false`). The legacy HS256 signing key is revoked; the key inventory showed ES256 in-use and HS256 revoked. A sanitized Auth Admin probe with the retired legacy key returned HTTP 401 `UNAUTHORIZED_DISABLED_LEGACY_KEY` (request `01a23685-ed20-7eb8-b4ac-a653e4da26b0`). The legacy JWT was removed from the ignored local secrets file. A temporary replacement `sb_secret_` key used for Auth Admin work was deleted after the password updates and its local copy removed. |
| Session impact assessment | PASS | Before revocation, 22 active Staging sessions were identified across the four known disposable test accounts; no other active session was found. Revocation can invalidate outstanding JWTs. Both phones continued to load authenticated History from Staging after the key rotation. No production sessions or project were touched. |
| Staging API key and secret hygiene | PASS for this incident | The replacement publishable key remains in ignored local test config. Test passwords are stored only in ignored local secrets. The legacy service-role JWT and temporary Auth Admin secret are absent. No credential values were printed into this evidence, screenshots, or Git. |
| Android native Maps tiles | BLOCKED / separately deferred | `GOOGLE_MAPS_ENABLED=false`. Server Places/Routes and GPS evidence from the prior Cash E2E remains valid; native tile rendering still needs the Android-restricted key from its owner. |
| A06 acceptance | NO-GO overall | The physical History next-page gap is closed for the two authenticated devices. The integrated migration/replay chain, R06-X2 parity disposition, verified backup/restore, independent security/financial review, consumer sign-off, and broader nonproduction acceptance remain outstanding. |

The APK was built with Flutter 3.41.2 and English-only worktree path. Card, Stripe, payment capture, and production remain disabled/untouched. PR #169 remains draft and unmerged.

## Fresh two-phone Cash lifecycle - 2026-12-02

Run performed from isolated branch `test/p8-staging-cash-e2e`, source HEAD `2bdd45006d839226b6fd4b166777a98a0c63814c`, against Supabase Staging project `jhomdckzclgsxzubwpfq` only. Owner authorization reference: `P8-STAGING-CASH-20261202T091623Z`. No production operations occurred. The prior 72 focused History tests were not rerun because no application source changed in this run.

| Acceptance check | Result | Actual evidence |
|---|---|---|
| Driver readiness before Rider dispatch | PASS | Driver `074ca26e-cd84-435f-9e27-55031621845c` was authenticated on `RZ8N22A1SQL`, approved, available, actively sharing foreground GPS, and on Controlled Driver discovery before the Rider dispatched. The watcher accepted only an enabled offer matching the exact booking, quote, and vehicle. |
| Fresh Rider Places, GPS, route, and authoritative fare | PASS | Authenticated Rider `7abfa9bb-6fd3-47bd-ae6c-94bace78b797` selected Abdali Mall from live Places results and current permitted GPS. Staging route/fare confirmation was Cash, JOD 5.65 / 5,650 fils, quote `cc5af472-9a22-42c3-867e-cead47f91c82`; booking `90567a4f-b50f-4603-b95e-b4f269ac891d`. Android native map tiles remained disabled. |
| Offer, Driver, and vehicle identity | PASS | Accepted offer `131293cc-a009-40a3-bc2e-4397c6fa8fb7` linked booking `90567a4f-b50f-4603-b95e-b4f269ac891d`, quote `cc5af472-9a22-42c3-867e-cead47f91c82`, approved Driver `074ca26e-cd84-435f-9e27-55031621845c`, and active vehicle `332b9384-7a70-4f38-9959-8c794103eac8`. Offer status was `accepted`. |
| Canonical Trip creation and in-app acceptance | PASS | Trip `aafb7a38-0ef7-4d8b-bfe0-8939e0b825b1` was created by the accepted offer. The Driver app accepted the exact offer before expiry. Staging linked the Trip to the same booking, quote, Rider, Driver, vehicle, Cash method, and 5,650-fils authoritative fare. |
| Driver arrival and start controls | PASS | On the Driver app, `Head to pickup`, `Mark arrived`, and `Start trip` advanced the Trip through `driverArriving` v2, `driverArrived` v3, and `inProgress` v4. Staging `trip_status_events` records all five lifecycle transitions with the assigned Driver as actor. No Trip state was edited directly. |
| Trip-linked GPS handoff and Rider tracking | PASS | After assignment the foreground Driver publisher emitted 22 rows linked to the exact Trip. Rider tracking displayed the same Trip and synchronized `driverArriving`, `driverArrived`, `inProgress`, and final `completed` v5 states. No coordinates are included in this report. |
| Driver Cash completion | PASS | The Driver's canonical acceptance build exposed `Ready to complete`; the enabled `Complete Cash trip` action completed this Trip once. Staging recorded `completed` v5 and one canonical receipt `584c8199-64ed-45a1-9766-66dd9806dc2f`. The completed screen showed receipt verified; the completion action was no longer available after completion. |
| Cash and payment-provider isolation | PASS | Staging recorded one Cash payment, `cash_status=paid`, 5,650 fils, `card_status=null`, `provider_name=null`, one Cash receipt for 5,650 fils, no provider reference, and zero payment attempts. No Card, Stripe, or payment-provider request occurred. |
| Rider canonical History row and exact details | PASS | Rider History showed the newly completed Cash Trip as its newest completed row. Opening it showed exact Trip `aafb7a38-0ef7-4d8b-bfe0-8939e0b825b1`, `Completed`, `CASH`, JOD 5.65, canonical Cash `paid`, and receipt issuance verified. |
| Driver canonical History row and financial privacy | PASS | Driver History showed the same completed Trip. Its detail exposed Trip ID and completed status; it did not expose the Rider's payment method, amount, payment status, or receipt. |
| Pagination on the physical History screens | NOT EXERCISED | The test accounts had only two completed Rider entries and one Driver entry, so the live lists did not expose a next-page boundary/control. Cursor pagination remains covered by the previously passing 72 focused History/navigation tests; this physical run does not claim a second-page traversal. |
| Android native Google Maps tiles | DEFERRED | `GOOGLE_MAPS_ENABLED=false`; the Rider's map fallback remained visible. Places, GPS, route, and authoritative fare worked. Native Android Maps tiles are the separately deferred check and were not used as evidence for this lifecycle. |
| Card, Stripe, and production | PASS / untouched | Rider payment method was Cash; Staging had no card status, provider, or attempt. No production endpoint or project was used. |

### Acceptance build used for completion

The installed Driver APK lacked the separately approved compiled Cash-completion gate, so the Driver alone was rebuilt from `lib/main_acceptance.dart` with the existing Staging owner scope and approval reference above, `RIDEX_APPROVED_OFFER_COMMANDS=true`, `RIDEX_ENABLE_TEST_DRIVER_CANONICAL=true`, `RIDEX_ENABLE_TEST_DRIVER_CASH=true`, and `RIDEX_APPROVED_CASH_COMPLETION=true`. The build kept the Staging `.env.json` endpoint, Android Maps disabled, and Card/Stripe disabled. APK SHA-256: `E048718F6F0E5C7B7151D0555114C2512DC70D4387BAE2BECD8F8D16CDEE1627`; installed by update only on Driver `RZ8N22A1SQL`, preserving its authenticated app data. Rider was not rebuilt or reinstalled. No application source changed.

### Decision

The fresh two-phone Cash Trip lifecycle, GPS handoff, Rider tracking, canonical completion, both History details, Cash provenance, and payment-provider isolation **PASS**. Phase 8 remains **NOT ACCEPTED**: physical History pagination beyond the first visible page was not exercised, native Android Maps tiles remain separately deferred, and the outstanding A06 acceptance assessment is not replaced by this E2E run. Do not interpret this result as a merge or production release approval.
