# P9-Y06D — Phase 9 Frontend/Backend Integration

**Readiness: PARTIAL.** Moath's persisted-mode UI is integrated with Yousuf's real Supabase adapter and authenticated routes. Phase 9 is not fully accepted because Sanad's notification/rating UI contract gaps remain, and repository-wide baseline test failures remain unresolved. No change was merged into `main`.

## Sources and Git state

- Assigned branch: `feature/p9-yousuf-backend`, starting at `4269fb158b1cf30c1eeed9cd4afe7690872403c2`.
- Latest `origin/main`: `2a6d3d1fd3fd256bf61ca466ceae47a2db3d547e`, from merged Moath PR #177.
- PR #177 head: `b0daf4c9114f65b27b7c377ef0cac69b7f3ae4ca`; merge commit: `2a6d3d1fd3fd256bf61ca466ceae47a2db3d547e`.
- Yousuf branch merged `origin/main` normally with no conflicts at `98a069ff58154c1cb6208e8c78b30ba6efa77271`.
- Previous Y06C work, P9-Y01 through Y05 migrations/adapters/tests/docs, and Sanad PR #174 source remain on the feature branch. No migrations were changed.
- Seven pre-existing stashes were preserved.

## Moath Driver/Admin integration

`SupabaseDriverAdminBridge` and the concrete `p9DriverAdminRepositoryProvider` are composed in `P9DriverAdminRoute`. The route validates the current app session, exact role, blocked state, current Supabase user, and unexpired SDK session. The bridge separately verifies actor/session identity before and after asynchronous operations, including JWT session ID, and discards stale results.

The route-level `ProviderScope` overrides all three feature providers together:

- `driverAdminSessionProvider` with the authenticated actor ID.
- `driverAdminRepositoryProvider` with the concrete Supabase bridge.
- `driverAdminModeProvider` with `DriverAdminMode.persisted`.

The feature scope is keyed by the current `SessionState`, so logout, account switch, or role change tears down the controller and clears old profile, application, Trip, and Cash state. If Supabase configuration/session is missing, stale, or mismatched, the route renders an unavailable state and does not fall back to the preview fake.

### Activated paths

- `/driver/admin` — Driver-only workspace. Entry is linked from Driver Home. Driver profile/status is derived from the authenticated actor; active vehicle data uses the existing owner-scoped read; Trip list/detail uses the authorized Driver history reader, never the Admin-only Trip RPC.
- `/admin/driver-admin` — Admin-only application review, Trip list/detail, and sanitized Cash visibility. Entry is linked from the existing Admin payments screen; `/admin` itself and its established Phase 8 payment panel remain intact.

The Admin workflow sends the expected application version and required rejection reason. Success appears only after the authorized versioned backend result is returned and the session is revalidated. Stale decisions use the existing conflict/refresh path. Preview fakes retain `PreviewDriverAdminRepository`; the controller forces these to Preview Mode even if a persisted mode override is supplied. No fake repository is registered by the production routes.

Cash remains a separate, read-only, sanitized Cash projection. It excludes Card/provider data, does not mutate payment status, and does not treat Cash selection or Trip completion as payment confirmation. No route or provider changes enable Stripe/Card.

## Omar and Sanad status

- Omar's `/rider/profile-help` route remains active with the real profile/Help bridge and Rider guard.
- Sanad's existing notification/rating bridges and concrete providers remain intact. His presentation routes remain inactive until the UI consumes exact unread totals (or labels page counts), supports cursor-paged or explicitly bounded rating history, and uses neutral unauthorized messaging. PR #174 was not changed.

## Verification

### Flutter

- `flutter test test/p9_driver_admin`: **30 passed** (updated Moath suite).
- `flutter test test/p9_backend`: **79 passed** (final rerun, including the registered GoRouter entry points).
- New route-composition tests: **8 passed**; they verify Rider route preservation, actual GoRouter registration, Driver/Admin role isolation, and fail-closed behavior without Supabase config.
- `flutter test test/session_route_guards_test.dart`: **12 passed**.
- `flutter test test/admin_payment_r04_security_test.dart`: **8 passed**.
- Scoped `flutter analyze --no-pub` for P9 backend/Driver/Admin, affected screens/router, and focused tests: **no issues**.
- Formatting and `git diff --check`: passed.
- Full offline `flutter test --reporter compact`: **3,324 passed, 6 skipped, 3 failed** on the full-suite run; two additional route-registration tests added afterward pass in the focused route suite. The three failures are known unrelated baseline issues: two existing architecture-boundary allowlist assertions for `lib/features/rider_payments/data/supabase_rider_financial_reader.dart` and `lib/core/repositories/supabase_driver_trip_history_repository.dart`, and compile errors from undefined `DriverHandoffReadState` in `test/driver_completion_status_screen_test.dart`. No new Y06D-owned failure appeared. The app-launch smoke test passed.

The existing Moath widget/controller suite additionally covers fake Preview Mode, false persisted-success prevention, versioned approval, stale decision messaging, Cash display as unpaid/read-only, and state clearing on session changes. Bridge tests cover Driver-owned Trip history, Admin authorization, versioned decision requests, sanitized Cash mapping, blocked/role failures, and stale-session rejection.

### PostgreSQL / pgTAP

The isolated local Docker harness replayed **51 migrations twice**. Relevant role, Admin payment, and P9-Y01 through Y05 suites produced **490 passing assertions, 1 known baseline failure, 0 new failures**. The only failure remains test 013's legacy RPC signature inventory assertion. P9-Y05 authorization tests and real concurrent Admin decisions passed: two independent database sessions produced one versioned winner and one stale loser. No hosted/shared database was accessed.

## Remaining work and readiness

1. Sanad must address unread-total display, rating-history pagination/bounded-history semantics, and neutral unauthorized copy before activating his routes.
2. The two old architecture allowlist assertions and undefined `DriverHandoffReadState` test compile error need baseline correction or explicit disposition before the whole repository can be green.
3. The legacy test 013 RPC inventory assertion remains a documented database baseline issue.

**P9-Y06D: PASS for Driver/Admin integration; Phase 9 overall: PARTIAL.** Driver/Admin routes are activated with persisted mode only for the real authenticated Supabase bridge. Phase 9 is not fully accepted and no final PR to `main` is being opened here.
