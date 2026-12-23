# RideX Heritage Phase 2 visual audit

## Baseline and authority

- Assigned branch: `feature/heritage-integration`
- Preserved implementation checkpoint: `9221a1e`
- Approved prototype: `4badc883599cb092c8fce4782f16a975bceccf98`
- The exact prototype commit is present in the local Git object database. Its `ui-lab/` tree contains the original HTML, CSS, JavaScript, assets, prototype screenshot sets, and final Rider screenshots. The prototype was extracted read-only outside the checkout at `C:\Users\omar2\AppData\Local\Temp\opencode\heritage-visual-audit\prototype\ui-lab`.
- The visual reference used for the final screen matrix is `ui-lab/screenshots/final-qa-21/{light-en,dark-ar}` from that commit. Rider references are 390 × 844 pixels.

## Findings and evidence

| Candidate cause | Evidence | Finding |
| --- | --- | --- |
| Incorrect Flutter implementation | At the corrected 390 × 844 viewport, the pre-audit Rider Home still placed the map largely below the bottom navigation; the prototype places the compact map in the first viewport. Route & Vehicle Selection was a scrolling form with no visible map, while the approved design is map-first with a docked selection sheet. `RideCurrentLocationMap` centered an opaque unavailable-map notice over the artwork. | Confirmed. The native screen hierarchy and map fallback presentation needed correction; passing behavior tests had not covered visual equivalence. |
| Screenshot harness rendered different screens/states | The original `integration_test/heritage_rider_capture_test.dart` passed each screen widget as a `child` in a newly defined one-route `GoRouter`, bypassing the production route table, session redirects, and normal app root. It did not assert the rendered route/screen. Reusing the app root without a per-capture key also allowed stale route presentation in the first production-router experiment. | Confirmed. The capture harness is being changed to mount `RideXApp` with the production `appRouterProvider`, seed only authorized deterministic adapters/data, assert resolved production route, and remount per capture. Captures are not accepted when a route resolves to the wrong page. |
| Incorrect viewport dimensions | The previously reviewed PNGs are 1080 × 2400; the approved Rider screenshots are 390 × 844. On `ridex_api35`, the original capture therefore compared different logical dimensions and different density. The emulator was set to 390 × 844 at 160 dpi for the matched captures. | Confirmed. The old gallery comparison was not viewport-equivalent. Fresh emulator screenshots use the approved 390 × 844 reference dimensions. |
| Offline adapters/configuration | Capture adapters return deterministic GPS/route results; Maps are unconfigured in this laptop environment. The current fallback is a native vector map, not the approved prototype’s full illustrated Amman map. The prior centered warning obscured most map artwork. | Confirmed as a map-content difference, not a reason to accept the mismatch. The warning was reduced to a compact, non-blocking notice; no credentials or live backend claims are introduced. Vector artwork cannot reproduce live Google tile labels exactly. |
| Incorrect prototype references | The exact approved checkpoint exists and includes the HTML/CSS/JS, assets and screen captures. The final reference set is 390 × 844, with `final-qa-21` Rider screen files. | Not confirmed. There was no need to substitute a different prototype checkpoint. Historical concept/review screenshots in the same tree are distinguished from the final screen matrix. |
| Legacy widgets overriding Heritage | The current rider bottom bar and account layout did not match the final reference information architecture: tabs were History/Profile/Settings rather than Activity/Saved/Account; profile surfaced placeholder metrics/rewards; Settings/Notifications showed legacy bottom navigation affordances not present in their final reference screenshots. | Confirmed. Rider-only navigation labels/routes and account content are being aligned to the prototype while retaining the existing Driver navigation and functional routes. |

## Correction and evidence status

Work is in progress. See the final comparison gallery and verification report after the corrections and clean recapture finish. No visual approval is claimed by this audit.
