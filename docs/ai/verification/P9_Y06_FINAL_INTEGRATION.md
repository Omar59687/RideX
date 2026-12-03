# P9-Y06 — Phase 9 Backend/Frontend Integration Status

**Status: PARTIAL. Phase 9 is not fully accepted.** This report records the
contract audit and verification on 2026-12-03. No teammate frontend files,
shared routes, providers, migrations, or payment configuration were changed.

## Source refs and team status

| Source | Current status | Integration evidence |
| --- | --- | --- |
| Yousuf backend branch | `feature/p9-yousuf-backend`; integration merge `2b80271fe65ea1d17425d1f5d3ddfbef7ad18ea1` | Contains P9-Y01 through P9-Y05 plus the safely merged latest main. The stabilization commit will follow this source merge. |
| `origin/main` | `dfd5fbb5ddfbee0115f706f7fc534ee9bc0fe4d7` (`feat(p9-moath): add offline Driver and Admin workspace`) | Fetched and merged with a normal merge after a clean status and a conflict-free `git merge-tree` preview. It includes Omar P9-O01–O03 merge `7730c424f43b57aff6709b9004fac718f55b1fd6` and Moath PR #173 head `0b9fc5a7474a8baf320e20326de056b21448893f`. |
| Omar PR #172 | Merged; head `cb86294ec84ecb33c483bae300b9cd3759bfc93f` | Frontend contract is offline-only. It does not carry Help category/priority, Trip/Payment references, idempotency key, or pagination. |
| Moath PR #173 | Merged; head `0b9fc5a7474a8baf320e20326de056b21448893f` | Focused PR comment reports `test/p9_driver_admin`: 17 passed and scoped analysis clean. Hosted workflow still has baseline failures (see below). UI remains offline-only. |
| Sanad | No matching remote branch or Phase 9 PR found | Notifications/Ratings frontend integration contract unavailable; no APIs or UI were invented. |

The merge preserved all Yousuf commits and existing stashes. No rebase, reset,
or branch switch was performed. The merged work is on the assigned Yousuf
branch only; `main` was not changed.

## Backend contracts audited

The concrete adapters and their matching server functions are present in the
Yousuf branch:

| Work | Database contract | Adapter behavior |
| --- | --- | --- |
| P9-Y01 profile | Authenticated owner read; owner update restricted to `display_name` | `SupabaseRiderProfileAdapter`; validates active Rider identity and session before/after I/O; blocked or switched sessions fail closed. |
| P9-Y02 notifications | `user_list_notifications(integer,timestamptz,uuid)`, `user_get_notification(uuid)`, `user_unread_notification_count()`, `user_mark_notification_read(uuid)`, `user_mark_all_notifications_read()` | Recipient-only, active/unexpired records, bounded deterministic cursor; persistent idempotent read state; no user notification creation/write path. |
| P9-Y03 ratings | `rider_create_rating(uuid,smallint,text,jsonb)`, `user_list_ratings(text,integer,timestamptz,uuid)`, `user_get_rating(uuid)` | Authenticated completed-Trip owner submission; canonical identities; unique-Trip duplicate conflict; authorized history and cursor. |
| P9-Y04 help | `user_create_help_request(text,text,text,public.help_request_priority,uuid,uuid,text)`, `user_list_help_requests(integer,timestamptz,uuid)`, `user_get_help_request(uuid)` | Authenticated owner-scoped submit/list/detail, bounded cursor and persisted status; idempotency conflict on payload substitution. Existing Admin assignment/resolution calls stay Admin-only. |
| P9-Y05 Admin | `admin_list_driver_applications(text,integer,timestamptz,uuid)`, `admin_get_driver_application(uuid)`, `admin_decide_driver_application(uuid,integer,text,text)`, `admin_list_trips(integer,timestamptz,uuid)`, `admin_get_trip(uuid)`, `admin_recent_cash_payments()` | Admin-only application and Trip reads; version-checked decisions; sanitized Cash-only projection. No client direct writes or lifecycle/payment mutation. |

Y01–Y05 implementation docs remain the detailed authority for argument
semantics, schemas, authorization, pagination, SQLSTATE/error mapping, and
database evidence. The Flutter adapters validate actor identity around async
operations and map backend failures to typed outcomes without surfacing raw
database text. Cash visibility retains canonical statuses and does not treat
Cash selection as collection or settlement.

## Frontend mapping and integration decisions

### Omar Rider profile and Help

Omar's `RiderProfileHelpScreen`, `riderWorkspaceSessionProvider`, and
`riderProfileHelpRepositoryProvider` are present on `origin/main`; his handoff
describes the feature as offline-only and not mounted in production routes.
Profile display/name edit maps to Y01. A safe persistent Help mapping cannot
currently be made: the frontend draft has only `subject` and `message`, while
the Y04 creation operation requires a valid category and priority and supports
optional Trip/Payment references and an idempotency key. Its list contract also
does not accept a cursor. Guessing these values, weakening validation, or
calling a persistent adapter behind a button labeled “Create local help
request” would misrepresent persistence. No route/provider wiring was added.

**Omar follow-up:** extend the Help draft with explicit category and priority,
optional Trip/Payment references, and a safely generated/reused idempotency
key; expose paged list state and a load-more operation; distinguish persisted
success from local preview; then provide a route-level current-session
composition. Yousuf can then wire Y01/Y04 adapters and re-run the focused route
and session-isolation tests.

Backend validation requires category `trip`, `payment`, `safety`, `account`, or
`other`; priority `low`, `normal`, `high`, or `urgent`; subject length 1–160;
message length 1–4000; and an adapter-supplied key of 1–128 characters. The key
must be retained across uncertain retries. Optional Trip/Payment IDs must be
authorized and compatible. The list request must expose `limit` (1–100) and
the paired `(created_at,id)` cursor so it calls
`user_list_help_requests(requested_limit,cursor_created_at,cursor_id)` without
an unbounded read. The UI's subject/message-only draft cannot safely fill these
fields.

### Moath Driver/Admin

Moath's merged `DriverAdminRepository` requests offset pagination and a
decision without an expected version. Y05 uses cursor pagination and requires
the expected application version for decisions. Its safe Driver profile
projection does not include vehicle fields requested by the UI; its Admin Trip
projection omits route labels, and Y05 intentionally does not fabricate them.
The Cash projection is a sanitized `AdminCashPayment`, not the UI's broader
`CashPayment` model. These need explicit typed mapping rather than constructing
fake fields. Session IDs and roles must come from the existing authenticated
session, not feature-local caller assertions.

The PR's author comment reports focused UI tests and analysis passing on the
latest head (17 tests). Its broader GitHub checks include unrelated baseline
failures: Card-only Phase 8 assertions and legacy RPC inventory in database
tests; a Deno environment permission failure; and Flutter architecture-boundary
and legacy Driver compile failures. These do not establish P9-Y05 UI/backend
integration readiness. No Yousuf adapter or production route was added because
the current Yousuf branch does not contain the merged Moath interface, and the
contract mismatches require a reviewed mapping.

**Moath follow-up:** adopt version-aware review commands and server-owned
pagination tokens, or approve an adapter that safely traverses cursor pages
behind offset requests; agree which authorized vehicle fields and route data
are needed; update Cash UI types to consume the sanitized projection; bind the
workspace to the live session; then rerun focused and full checks on the merged
source.

The smallest contract changes are: carry the application's canonical profile
`version` and rejection reason in `DriverApplicationView`; pass that version
and an optional rejection reason into `reviewApplication`; expose a cursor
instead of `offset` for `readApplications` and `readTrips`; represent Admin
Trip fields using the Y05 safe projection (`tripId`, rider/driver IDs, status,
timestamps, version) and show route labels as unavailable until an authorized
source is approved; and replace the broad `CashPayment` UI dependency with a
sanitized Admin Cash view (`paymentId`, `tripId`, `bookingRequestId`,
`finalAmountFils`, `currency`, canonical Cash `status`, `version`). Do not map
`bookingRequestId` to an idempotency key or fabricate vehicle/route fields.

### Sanad Notifications/Ratings

No Sanad branch or PR was found in GitHub branch and PR searches. Consequently
there is no frontend contract to match for notifications or ratings. Y02/Y03
remain backend-only. No substitute interface, fake repository, or UI code was
created.

**Sanad follow-up:** publish the notification/rating interface and models,
including cursor shape, unread/read operations, duplicate rating result,
session-expiry mapping, and authorized rating history; then implement and test
the adapter mapping against those exact interfaces.

## Verification

| Check | Result |
| --- | --- |
| Worktree and branch | PASS — clean before sync; `origin/main` merged normally into the assigned branch. Existing stashes preserved. |
| Omar focused UI tests | PASS — `flutter test test/p9_rider`: 10 passed. |
| Moath focused UI tests | PASS — `flutter test test/p9_driver_admin`: 17 passed on merged source. |
| Backend adapter tests | PASS — `flutter test test/p9_backend`: 47 passed. |
| Auth/session/route/Cash regression | PASS — selected auth, session revocation/epoch/route guards, Rider routing, Cash production, and Cash selection tests: 162 passed, 2 skipped. |
| Scoped Dart analysis | PASS — Yousuf backend, Omar, and Moath feature/test paths: no issues. |
| Yousuf Dart formatting | PASS — `lib/features/p9_backend` and `test/p9_backend` unchanged by dry-run formatter. |
| Teammate UI formatting | NOT APPLIED — dry-run reports 10 existing Omar/Moath files would be reformatted. Those owned files were left untouched. |
| Full local migration replay | PASS — 51 migrations applied in each of two isolated disposable replays; exact history, zero approvals. |
| Y01–Y05 and relevant database regression | PASS with baseline — 490 assertions passed, 1 known failure, 0 new failures. P9-Y01 through Y05 contributed 186 passing assertions (26 + 30 + 45 + 51 + 34). Regression tests covered role boundaries, foundation security, notification/help/rating, lifecycle, safe exposure, and migration 027 payment reads. Real independent-session Admin decision concurrency completed with one versioned winner and one stale loser. |
| Legacy database test 013 | Known baseline failure — RPC signature inventory assertion 11. No new Y06-owned DB failures. |
| App launch smoke | PASS in isolation and in the repeated full suite. Test, harness, app, onboarding, and splash source match `origin/main` byte-for-byte. The one prior full-suite failure did not recur; it is a transient/non-reproducible suite-run failure, not a main-vs-feature source regression. The triggering condition was not captured, so no more specific cause is asserted. |
| Full non-live Flutter suite | 3,208 passed, 6 skipped, 3 failed on the merged pre-allowlist-fix run. It reported (1) the Y02–Y05 Supabase infrastructure files missing from the architecture allowlist, (2) the existing Rider payment reader missing from the feature infrastructure allowlist, and (3) the legacy Driver completion test compiling against undefined `DriverHandoffReadState`. After adding only the Y02–Y05 allowlist paths, the focused architecture test confirmed those paths are cleared, then still failed on (2) and on the existing Driver history repository missing from the SDK allowlist. |
| Omar production route integration tests | NOT RUN — no production route/provider wiring exists. |
| Sanad UI/adapter tests | NOT RUN — no published implementation found. |

The architecture allowlist update is Yousuf-owned test infrastructure only;
it classifies the existing concrete Y02–Y05 adapters as infrastructure, as
Y01 already was. The remaining architecture failures refer to the separate
Rider payment reader and legacy Driver history repository, both present on
`origin/main`. The undefined `DriverHandoffReadState` compile error is also
outside the Phase 9 backend/UI integration.

The latest Moath PR workflow baseline reports 1 Deno failure caused by the
`P8_HTTP_CONTAINER` environment permission, database failures in existing
Card-only expectations and legacy RPC inventory (while the project graduation
scope remains Cash-only), and Flutter failures in two architecture-boundary
expectations plus a legacy Driver test compile error. Keep these separate from
P9 integration-owned failures.

## Readiness and remaining actions

**P9-Y06 readiness: PARTIAL.** Available backend contracts are audited, and
Yousuf backend adapters pass their focused suite. No teammate frontend contract
is yet wired to production. Phase 9 must not be declared accepted or merged to
`main` until:

1. Omar updates the Help request and pagination contract and the Rider route is
   wired with current-session Y01/Y04 adapters.
2. Moath and Yousuf agree version, pagination, vehicle/Trip field, sanitized
   Cash, and session mappings; adapter and focused/full tests pass on merged
   sources.
3. Sanad publishes notification/rating frontend interfaces and the Y02/Y03
   adapter integration is implemented and verified.
4. Full migrations and applicable database, authentication/RLS, Flutter, route,
   session-switch, and Cash-only regressions pass, with known baseline failures
   explicitly isolated.
5. The team reviews the final integration and explicitly approves any merge to
   `main`.

No Card/Stripe functionality, payment mutation, production deployment, or
paid infrastructure is enabled by this work.
