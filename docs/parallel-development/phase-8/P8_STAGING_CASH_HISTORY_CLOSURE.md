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
