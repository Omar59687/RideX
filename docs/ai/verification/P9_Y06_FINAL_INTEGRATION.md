# P9-Y06E — Notifications and Ratings Integration

**Readiness: PARTIAL.** Sanad's updated Notifications and Ratings contracts are integrated on Yousuf's feature branch, with authenticated routes and real Supabase adapters. Phase 9 is not ready for a final reviewed PR to `main` until the known baseline failures are resolved or explicitly accepted. No change was merged into `main`.

## Source and Git state

- Yousuf feature branch before this integration: `1c539fc766599189839187d801a2ecdb1eb910b9`.
- Latest checked `origin/main`: `2a6d3d1fd3fd256bf61ca466ceae47a2db3d547e` (unchanged during this integration).
- Sanad PR #178: open, draft, mergeable at the checked revision; source commit `5d9c49a71819c81f969bcf40029492ba408baa8a`.
- Sanad's preceding integrated base: `07532eb13104bd06555b6ea0ac18eb443616607e`.
- Sanad's feature branch was staged as a normal `--no-ff --no-commit` merge into `feature/p9-yousuf-backend`. The delivery commit records this merge and combines the published UI/controllers/tests with Yousuf's backend files; no unrelated source was deleted.
- PR #174 and PR #178 remain open and unchanged. Seven existing stashes remain preserved.
- No migration was added or edited for Y06E.

## Activated integration

### Notifications

- Rider route: `/rider/notifications`.
- Driver route: `/driver/notifications`.
- Home entry points navigate to these role-specific routes; the legacy `/notifications` Phase 8 path remains registered and keeps its shared route policy.
- `p9EngagementNotificationRepositoryProvider` constructs `SupabaseEngagementNotificationBridge` over `SupabaseNotificationAdapter` and derives role/identity from the trusted session actor.
- `p9EngagementNotificationControllerProvider` injects the bridge's `totalUnreadCount` as `totalUnreadCountLoader`. The displayed total is the backend count, not the count in the loaded page. Successful read and mark-all-read mutations refresh the total.
- Existing recipient-scoped detail/list reads, keyset cursor, mark-read, mark-all-read, expired-session and account-switch checks remain in place. Safe payload values stay outside the UI model.

### Ratings

- Rider history route: `/rider/ratings`.
- Driver received-history route: `/driver/ratings`.
- Rider submission route: `/rider/rating/:tripId`. The legacy `/rider/rating` Phase 8 route remains unchanged.
- `SupabaseTripRatingBridge` implements Sanad's `PagedTripRatingRepository`. It encodes canonical opaque Base64URL cursors for the database `(created_at, id)` keyset; validates cursor format, page bounds, order, ownership, IDs, duplicates, and forward progress; and checks session identity after each request.
- Rider history uses the authorized submitted scope; Driver history uses the authorized received scope; Admin history is denied. Submission remains Rider-only and the backend verifies completed Trip ownership and the canonical Driver. `PT409` maps to `alreadyRated`.
- Legacy `listMyRatings()` remains compatible and fails closed when its bounded drain cannot prove it loaded the complete history.

### Route and session controls

- GoRouter and existing `redirectForLocation` guards enforce Rider-only routes and Driver-only routes; submission is Rider-only.
- Provider composition requires an authenticated, non-blocked matching app user and a configured, live Supabase session matching the app identity. The backend bridge rechecks session/actor identity around I/O. Route/provider keys clear stale UI/controller state when the app session changes.
- Missing backend configuration renders an unavailable state. No fake repository is registered as persisted. Existing Phase 8 Cash/Trip route behavior is unchanged.

## Verification

All Flutter tests below ran serially on the local checkout.

| Suite | Result |
| --- | ---: |
| Sanad `test/p9_engagement` | 86 passed |
| Yousuf `test/p9_backend` | 89 passed |
| Moath `test/p9_driver_admin` | 31 passed |
| Omar `test/p9_rider` | 18 passed |
| Session route guards | 12 passed |
| Admin Cash security | 8 passed |
| P9 route composition additions | 16 passed within backend suite |
| Rating bridge pagination/session additions | 2 passed within backend suite |

- Scoped `flutter analyze --no-pub` for changed feature/router/test paths: passed with no issues.
- Full `flutter analyze --no-pub`: reports the same existing project-wide lint backlog and the `DriverHandoffReadState` undefined-name errors in `test/driver_completion_status_screen_test.dart`; the integration-scoped analysis passes.
- `dart format` for changed implementation and tests: clean.
- P9-Y06E's direct architecture-boundary failure was fixed by removing the Supabase SDK import from the route wrapper; auth identity/session validation remains in providers and adapters. The architecture suite now has only its known legacy Driver-history allowlist mismatch plus the existing Rider financial-reader allowlist mismatch.
- Full `flutter test --no-pub --reporter compact`: **3,357 passed, 6 skipped, 3 failed**. The failures are the two existing architecture-boundary allowlist assertions (`supabase_rider_financial_reader.dart` and `supabase_driver_trip_history_repository.dart`) and the existing compile error in `driver_completion_status_screen_test.dart` for undefined `DriverHandoffReadState`. Re-running that test reproduced the same compile failure. No P9-Y06E test failed.
- Isolated Docker/PostgreSQL harness: **51 migrations applied twice**; focused suites **490 assertions passed**, the known legacy test `013_phase3_rls_rpc_hardening.test.sql` RPC inventory assertion failed, and there were **0 new failures**. P9-Y01 through P9-Y05 security suites passed. The independent-session concurrent Admin decision test had one versioned winner and one stale loser.
- No hosted database was accessed.

## Remaining blockers

1. Resolve or formally disposition the two legacy architecture allowlist failures and the undefined `DriverHandoffReadState` test compile error.
2. Resolve or formally disposition test 013's legacy RPC inventory assertion.
3. Keep PR #178 under its normal review; this integration does not merge or close it. No production deployment or Card/Stripe activation occurred.

**P9-Y06E integration: PASS. Phase 9 overall readiness: PARTIAL.** Notifications and Ratings routes are active on the feature branch; Phase 9 is not yet marked fully accepted and `main` remains untouched.
