# P9-Y06C — Phase 9 Frontend/Backend Integration

**Readiness: PARTIAL. Phase 9 is not accepted and is not ready for a final PR to `main`.** Yousuf's feature branch safely incorporates the latest verified `main`; a real Omar Rider Profile/Help bridge and guarded route are wired. Moath and Sanad backend bridges/providers are available and verified, but their current presentation contracts still contain unsafe or incomplete semantics, so their production routes remain inactive.

## Source and Git state

- Repository: `Omar59687/RideX`.
- Yousuf branch: `feature/p9-yousuf-backend`, based on task starting SHA `f49b5c00ddf80b1eb22e2208efe5ade1b5ba7e34`.
- Latest `origin/main` incorporated: `ac9b4eb3a3ce0975cdf428bb9feb24abdf39539e` (Omar PR #176).
- Moath PR #175 merge commit: `ab68dcb363afee68b7396e65ec7b2aa1b32c2d7d`.
- Safe non-fast-forward merge commit on Yousuf's branch: `dd65e53824e1bd20063043ab0ed4cecdab5661ca`. It completed without conflicts. `main` was not modified.
- Sanad PR #174 source already present in this branch: `07532eb13104bd06555b6ea0ac18eb443616607e`. PR #174 was not merged or closed as part of this work.
- The P9-Y06C implementation is being committed after this report update; final branch SHA is the commit containing this report.
- No database migration changes were needed. P9-Y01 through P9-Y05 remain intact.

## Integration mapping

### Omar — Rider Profile and Help

`SupabaseRiderProfileHelpBridge` in `lib/features/p9_backend/rider_profile_help_bridge.dart` implements Omar's updated profile/help repository using the Y01 profile adapter and Y04 Help adapter. It maps name reads/edits, Help category and priority, optional Trip/Payment IDs, cursor pages, exact detail, and backend statuses (`open`, `assigned`, `resolved`) to the frontend status model.

Help submission forwards the draft's stable idempotency key unchanged. Retries must reuse that same key; the bridge does not synthesize a replacement after an uncertain response. Only verified persisted responses are marked persisted. The new `/rider/profile-help` route is protected by the existing Rider route guard and wraps Omar's screen in a session-scoped provider override; sign-out delegates to the shared `SessionController`. Missing or invalid session state fails closed. The route does not represent the local fake as persisted.

Omar's focused frontend tests pass 18/18. The route and bridge contract tests are included in Yousuf's integration suite.

### Moath — Driver and Admin

`SupabaseDriverAdminBridge` in `lib/features/p9_backend/supabase_driver_admin_bridge.dart` implements the published Driver/Admin repository contract using the authorized P9-Y05 operations and existing Driver-owned trip history reader.

- Driver profile/status is read from authenticated current-user state; active vehicle data is read only through the existing owner-scoped policy and validated against the current Driver ID.
- Driver trip history uses `DriverTripHistoryReader`, never an Admin-only RPC. Unavailable Rider IDs or completion fields remain null; no values are invented.
- Admin application list/detail and approve/reject pass the expected version and rejection reason through the authorized backend decision contract.
- Admin Trip list/detail and Cash visibility use bounded, authorized, read-only operations. Cash remains sanitized and Cash-only; selecting Cash or completing a Trip is never treated as successful collection.
- Session identity, role, blocked state, and stale async responses are checked before and after operations.

Concrete Riverpod providers are defined in `p9_integration_providers.dart`, but **Moath's production route is not activated**. His current screen still describes the workflow as an offline preview, labels commands as local, and reports a local-only decision after the concrete repository call. Activating it would misrepresent persistence. Required Moath UI change: distinguish persisted and preview modes, remove local-only success wording when using the real repository, and show success only after a persisted decision result. No Moath-owned UI file was modified.

Moath's focused tests pass 28/28 on the combined source.

### Sanad — Notifications and Ratings

The existing Y06B notification and rating bridges are reused, with concrete providers exposed by `p9_integration_providers.dart`.

- Notifications support Rider/Driver authorization, exact unread total from the backend, persistent mark-read/mark-all-read, and stable keyset pagination. The opaque frontend cursor carries the backend `(created_at,id)` cursor and rejects malformed/non-advancing pages.
- Rating submission checks current Rider session and delegates to the completed-Trip ownership RPC. Duplicate SQLSTATE `PT409` maps to `alreadyRated`; authorization errors remain generic and do not disclose another Trip's existence.
- Rating history reads only authorized records. The bridge can drain up to 1,000 ratings and fails closed if more exist; it does not claim a bounded partial page is complete.
- Identity and session changes invalidate stale results.

**Sanad production routes are not activated.** The frontend currently calculates unread count from loaded rows, while its `listMyRatings()` contract has no pagination, and its unauthorized copy describes session expiry. Required Sanad changes: consume exact `totalUnreadCount` or label a loaded-page count as such; add cursor-aware rating history (or clearly label an explicit bounded history); and use neutral authorization copy. No Sanad-owned UI files were modified.

Sanad's focused tests pass 65/65.

## Provider and route readiness

- **Activated:** Omar's Rider Profile/Help route only. It is behind Rider guards and real session-scoped providers.
- **Prepared, not activated:** Moath Driver/Admin adapters and providers. Route activation waits for corrected persisted-versus-preview UI semantics.
- **Prepared, not activated:** Sanad notification/rating bridges and providers. Route activation waits for exact unread-count consumption, rating-history pagination semantics, and neutral unauthorized messaging.
- Existing Phase 8 Cash and Trip routes and shared provider composition were left unchanged.
- No hosted Supabase access, production deployment, Card/Stripe activation, or paid resources were used.

## Verification evidence

### Flutter

- Omar focused suite: **18 passed**.
- Moath focused suite: **28 passed**.
- Sanad focused suite: **65 passed**.
- Yousuf backend and bridge suite: **73 passed** (rerun after final provider/adapter edits).
- Session/route guard suite: **13 passed**.
- Scoped analysis over backend, Rider, Driver/Admin, engagement, router, and focused tests: **clean; no issues found**.
- Formatting: `dart format --output=none --set-exit-if-changed ...` passed; `git diff --check` passed.
- Full non-live Flutter suite: **3,318 passed, 6 skipped, 3 failed**. All three failures match known unrelated baseline issues: two architecture-boundary allowlist assertions for existing Phase 8 payment and Driver trip-history readers, and `DriverHandoffReadState` undefined in `test/driver_completion_status_screen_test.dart`. The same undefined identifier is the only scoped/full-analysis error; unrelated pre-existing warnings also remain. No P9-Y06C-owned failure was observed.
- Architecture-boundary test remains at **2 known failures** for those existing readers; the new Yousuf bridge paths are allowlisted.

### PostgreSQL / pgTAP

The isolated local Docker harness replayed **51 migrations twice** and ran the Y01-Y05 security regressions: **490 assertions passed, 1 known baseline failure, 0 new failures**. P9 task suites passed: Y01 26, Y02 30, Y03 45, Y04 51, Y05 34. Real independent-session Admin decision concurrency produced one versioned winner and rejected the stale competing decision. The sole failure is the documented legacy RPC signature inventory assertion in test 013. Y06C introduced no migration or database contract change.

No hosted/shared database was reset or modified.

## Remaining work before Phase 9 final review

1. Moath: update the Driver/Admin UI copy and result handling so real persisted operations are not described as local/offline preview; then route-test it with the real providers.
2. Sanad: consume the exact total unread count (or label page count), expose cursor-aware rating history or a clearly bounded product contract, and correct unauthorized messaging; then route-test real providers.
3. Resolve or baseline-document the existing architecture allowlist failures and `DriverHandoffReadState` test compile failure; rerun full analysis and Flutter suite.
4. Re-run the complete required suite after the teammate UI contract updates and obtain team review. Only then decide whether the feature branch is ready for a reviewed PR to `main`.

**P9-Y06C: PARTIAL. Final Phase 9 PR readiness: NO.** This task did not merge anything into `main` or open/merge/close PR #174.
