# RideX Current Status

## Phase 8 isolated Staging — initial hosted read-only preflight (2026-11-30)

**Target exclusively:** `RideX-Phase8-Staging`, Supabase ref
`jhomdckzclgsxzubwpfq` (`ap-south-1`). Owner-approved separate $0/month
project. Confirmed `ACTIVE_HEALTHY`, PostgreSQL 17.12, empty public schema,
zero applied migrations and no `supabase_migrations.schema_migrations` table.
`auth.sessions` exists with the checked session fields; extensions
`pgcrypto`, `pg_cron`, `pg_net`, `pgtap` are available. New-project
security and health advisor results were empty before RideX migrations.
All these are read-only checks, **not** proof of application compatibility.

**Protected original:** `ykasivejjchupswqyxpm` remains `INACTIVE`.
No original project, production data, GitHub `main`, Card gate,
Stripe dispatch or hosted database schema was changed during this preflight.

**Source input:** `fix/p8-driver-history-contract-regression` at
`496cc2dbc397a1920affec0403135ebd75a80f0f`. There are exactly
46 SQL files under `supabase/migrations`; the ordered chain has passed a
prior disposable Cloud Validation database job, but the latest Flutter-only
regression commit has no passing CI on that precise SHA. Before hosted push,
verify exact source SHA, immutable migration content and the Cloud Validation
results, and review SQL activation defaults (Card gate seeded disabled; Cash
runtime flag default OFF). This document is NOT migration/deploy acceptance.

### Version-preserving hosted migration procedure — staging only

**Never replay the SQL through separate ad hoc management-tool migrations**:
that would assign new remote migration version IDs different from the source
filenames, breaking future `db push` reconciliation. Never invent timestamps,
repair hosted history or replay the R06-X2 historical recovery operator.
Use a trusted authenticated Supabase CLI v3 environment that has checked the
following syntax with `supabase db push --help`. Do not check credentials,
database passwords, private keys or auth tokens into Git.

From a clean checkout of the exact reviewed source commit, with a Supabase
CLI session authenticated as the approved owner:

```powershell
$Target = 'jhomdckzclgsxzubwpfq'
if ($Target -ne 'jhomdckzclgsxzubwpfq') { throw 'Unexpected Supabase target' }
git rev-parse HEAD
supabase --version
supabase db push --help
supabase db push --dry-run --remote=$Target
```

**Stop** unless the dry run reports only the expected 46 original migrations,
no other schema or seed operations, and the target is explicitly the staging
ref above. Review each migration's dependencies and security implications,
including current Supabase platform version differences, before proceeding.
Do not add `--include-seed`, do not set any Card/provider/webhook activation,
and do not run `db reset --remote`. A separately reviewed interactive
`supabase db push --remote=$Target` (without `--yes`) preserves normal
migration history. Verify the resulting history and run RLS, GoTrue, Realtime,
Cash and fail-closed tests on staging, without inventing PASS evidence. The
current chat has **not** run that command; staging is still empty.

## P8 Driver canonical History integration — 2026-11-29

Implementation branch `feature/p8-driver-canonical-history` starts from the
verified `fix/p8-acceptance-flutter-const-scaffold` HEAD
`ee0c3cd08f4348c9b954349e592185cbe75538cb`. Driver History now has a dedicated
read-only Flutter contract, session-pinned Supabase repository, bounded
`(created_at DESC, trip_id DESC)` keyset paging, and exact Trip/TripStop details.
The implementation reuses the existing `trips_participant_select` and
`trip_stops_participant_select` policies (`008:857-864`), which bind reads to
`auth.uid()`, the assigned Driver, and the non-blocked account. No migration or
Driver Payment/Receipt permission was added. The Rider-only A04 RPCs remain
inaccessible to the Driver.

Driver History routes now use the canonical reader; exact hidden/foreign/`P0002`
results stay unavailable without revealing whether a Trip exists. The source
projection omits fares, rider identifiers, payment/receipt data and passenger
notes. Added SQL RLS assertions in `p7_d05_realtime_rls.test.sql`, repository
offline tests and Driver History navigation/detail/empty-state widget tests.
Execution is pending: Flutter, Dart, Deno, Docker, PostgreSQL and Supabase CLI
are unavailable in this workspace; GitHub CLI has no authenticated session.
Do not treat the new tests as passed until CI runs on this branch.

## P8-C06 final Driver verification and integration package - 2026-11-19

Branch `feature/p8-c06-driver-final-integration` stacks on approved C05 `27cfad6`,
C04 `c630ecc`, C03 `c152f44`, C02 `1bd8a96`, C01 `30a27aa`/`2c52bc3` and fetched
origin/main `3be1aa6`. Previous checkpoint worktrees remain clean and unchanged.
Fresh cumulative independent review: APPROVED, no critical/high/medium findings.
C06 adds final handoff/evidence and one formatter-only policy correction;
no semantic source fix or new feature was needed.

Full suite: **3,037 passed, 0 failed, 6 skipped** across 163 files; includes 1,518
Driver-focused tests in 44 files. All 31 cumulative changed Dart files analyze
and format cleanly. Full analysis retains 21 inherited diagnostics in ten files
identical to origin/main. Standard and gated acceptance Android debug builds pass;
neither APK was installed/launched. Flutter 3.41.2 / Dart 3.11.0 temporary resolution
was restored; committed lockfile unchanged, exact-lock enforcement still exits 65.

[Final package, manifest, review and results](../verification/P8_C06_DRIVER_FINAL_INTEGRATION.md).
[Exact Omar/Yousuf/Sanad handoff and safe integration order](../verification/P8_C06_OMAR_INTEGRATION_HANDOFF.md).
P8-C is **READY FOR OWNER INTEGRATION REVIEW**. Completion stays default-OFF:
Omar's shared-route/provider/lifecycle integration and Yousuf's reviewed Driver-safe
Payment projection remain activation dependencies. Hosted/device acceptance,
issue #149 and native power-loss/stale-lock limits remain open. No further Moath
Phase 8 checkpoint remains. No hosted mutations, financial/Stripe operations,
backend/shared-router/provider/other-feature edits, emulator/session operations,
push, PR, merge or deployment were performed.

## P8-C05 Driver Trip/Payment/Receipt handoff - 2026-11-19

Separate branch `feature/p8-c05-driver-completion-handoff` stacks on approved C04
`c630ecc`, C03 `c152f44`, C02 `1bd8a96`, C01 `30a27aa`/`2c52bc3`, origin/main `3be1aa6`.
Adds an explicitly read-only, session-scoped typed handoff with independent Trip,
Payment and Receipt outcomes. Driver finance access remains unconfigured: issue
#151 has no published final draft/fixtures and 020/027 deny Driver payment reads.
Existing completion/journal/recovery engines remain unchanged. Independent review
is APPROVED. Focused regressions: 619 passed, including 52 handoff tests;
seven changed Dart files analyze cleanly; Android debug build passed. Full analysis
retains 21 inherited diagnostics in ten unchanged files. Flutter 3.41.2 / Dart
3.11.0 requires temporary SDK resolution; exact lock enforcement exits 65 and the
committed lockfile remains unchanged.
See [C05 contract and exact owner dependencies](../verification/P8_C05_DRIVER_COMPLETION_HANDOFF.md).
Default-OFF, unchanged lockfile and earlier worktrees are preserved. C05 awaits
owner approval; C06 has not started. No hosted writes, financial/Stripe operations,
emulator actions, push, PR, merge or deployment.

## P8-C04 Driver active Trip restoration - 2026-11-19

Separate branch `feature/p8-c04-driver-active-trip-restoration` stacks on approved
C03 `c152f44`, C02 `1bd8a96`, C01 `30a27aa`/`2c52bc3`, and origin/main `3be1aa6`.
Extends the existing canonical repository/presentation owner with opt-in read-only
restoration, assignment rechecks, terminal/UNKNOWN/GPS presentation and a fresh
foreground owner. C01-C03 engines and legacy B10 runtime remain unchanged.
Final focused suite: 732 passed; changed-file analysis clean; Android debug build
passed. Full analysis retains 21 inherited diagnostics. Lockfile unchanged on
Flutter 3.41.2 / Dart 3.11.0. Independent review is APPROVED after lifecycle
replacement-race regressions/fixes.
See [C04 verification and exact integration request](../verification/P8_C04_DRIVER_ACTIVE_TRIP_RESTORATION.md).
Omar must wire the default-null Driver-owned provider/entry with reviewed inputs;
completion remains default OFF. Earlier worktrees remain clean. C04 awaits owner
approval; C05 has not started. No hosted writes, emulator operations, push, PR,
merge or deployment.

## P8-C03 durable journal and UNKNOWN recovery - 2026-11-19

Separate branch `feature/p8-c03-durable-completion-recovery` stacks on approved
C02 `1bd8a96`, reviewed C01 `30a27aa`/`2c52bc3`, and origin/main `3be1aa6`.
Existing journal/dispatch infrastructure is retained. Minimal Driver recovery
fixes revoke cached evidence on authority change, reject impossible completion
versions, preserve all terminal states and exclude rejected aggregate evidence.
New tests cover actual native journal ordering/faults, abrupt child-process exits,
restart/no-replay and A-B-A late callbacks. Final focused tests: 527 passed;
changed-file analysis clean; Android debug build passed. Full analysis retains
21 inherited diagnostics. Lockfile unchanged on Flutter 3.41.2 / Dart 3.11.0.
Independent review is APPROVED.
See [C03 verification and limits](../verification/P8_C03_DURABLE_UNKNOWN_RECOVERY.md).
Default-OFF and Omar's C02 integration handoff remain unchanged. Earlier worktrees
are preserved. C03 awaits owner approval; C04 has not started. No hosted writes,
emulator operations, push, PR, merge or deployment.

## P8-C02 canonical Driver completion interaction - 2026-11-19

Separate local branch `feature/p8-c02-canonical-driver-completion` stacks on
reviewed C01 `30a27aa`; origin/main remains `3be1aa6`. Reuses the existing Cash
controller/coordinator/journal with a default-off Driver-owned interaction gate,
post-staging authorization check and authenticated canonical reread before success.
No router/shared-provider/payment/backend changes. Focused regression: 429 passed;
changed-file analysis clean, full analysis retains 21 inherited diagnostics.
Android debug build passes on Flutter 3.41.2 / Dart 3.11.0; lockfile unchanged.
Fresh independent review is
APPROVED after a route-build notification fix and push/pop regression.
See [C02 behavior, tests and exact Omar handoff](../verification/P8_C02_DRIVER_COMPLETION_INTERACTION.md).
C01 worktree remains clean. C02 awaits owner approval; C03 has not started.
No push, PR, merge, hosted writes or accepted Phase 7 Trip changes.

## P8-C01 Driver lifecycle authority audit - 2026-11-19

Moath / Developer 3, issue #153. Local branch
`feature/p8-c01-driver-completion-flow`, based on origin/main `3be1aa6`.
Added read-only canonical transition preflight and RPC/trigger edge policy,
fake Trip/transition security tests, and disabled legacy Driver mock completion
so it cannot navigate to fabricated success. Existing completion coordinator,
command journal and recovery remain unchanged. Shared router/providers, Rider
UI, payments and migrations remain untouched.
See [C01 source path, verification and handoff](../verification/P8_C01_DRIVER_LIFECYCLE_AUDIT.md).
Final full suite: 2869 passed, 6 skipped, 0 failed. Focused initial suite: 51 passed.
Scoped analysis is clean; full analysis retains 21 inherited diagnostics.
Independent review found one medium fake replay-authorization defect, fixed with
seven negative regressions. Review verification: 321 focused tests passed;
changed-file analysis clean. APPROVED for local C01, awaiting owner approval.
C02 is not started. No push, PR, merge or hosted action.

## P7-B09 inactive Driver offer discovery - 2026-11-11

Local B09 from main `4278505` adds session-owned bounded normal-user offer SELECT
polling and advisory B08 offer locators; B07 independently rereads all evidence.
The canonical runtime remains default-off and unmounted. UNKNOWN recovery,
verified Trips, expiry, rollback, cancellation and financial stop gates remain
protected. Independent Astra High final review approves the inactive slice after
two reproduced recovery blockers were fixed. Focused checks and scoped analysis
pass. Full serial regression: 2668 passed, 0 failed, 4 intentional skips; focused
suite: 224 passed. Full analysis retains 20 inherited diagnostics (3 warnings,
17 infos), explicitly non-green.
See [B09 contracts, verification and owner handoff](../plans/P7_B09_DRIVER_OFFER_DISCOVERY.md)
for final serial totals and acceptance limits. B09A is preserved separately.
Next: owner PR approval, followed by separately approved nonproduction integration
and hosted/device acceptance. No push, PR, merge, deployment or activation here.


## Bounded app QA - 2026-11-09

QA from fetched main `1aa60fa` fixed home-to-booking Back navigation and stale
intermediate-stop search feedback (`13850de`). Final serial suite: 2427 passed,
0 failed, 2 live skips; scoped analysis clean; full analysis retains eight infos.
Galaxy A71 Debug smoke and native Profile search/Back/background/resume/relaunch
passed. Profile integration text injection timed out; real Maps/hosted Rider-Driver
and financial acceptance remain unverified. Astra High found no blocking changes.
See [full matrix, defects and limitations](../verification/FULL_APP_QA_2026-11-09.md).
No activation, hosted mutation, payment, receipt or merge was performed.


## R06 hosted migration verification - 2026-10-26

Against `origin/main` `29e5946`, read-only catalog inspection confirmed the hosted
reservation table/RPC schema and permissions match the committed SQL. The hosted
migration history uses version `20261026170603`; the repository filename uses
`20261026163720`. No reservation rows exist; Cash fixture values match the
previous acceptance record. The hosted `stripe-test-intent` Edge Function is not
deployed and source dispatch remains disabled. See [R06 hosted verification and
reconciliation](../../parallel-development/phase-6/P6_R06_DURABLE_PREPARATION.md).

## R06 durable Stripe preparation foundation - 2026-10-26

At PR #69 merge, based on main b740c16, R06 introduced a private reservation
migration (since confirmed deployed by the hosted catalog check above),
backend-only claim/evidence/read RPCs, durable handler composition and read-only
exact-provider-ID reconciliation. No Payment/Attempt state transition or replay
is introduced. Local Deno (83), SQL (31) and real concurrent/restarted database
claim checks pass; Stripe dispatch remains disabled. R06 stays PARTIAL
pending approvals, canonical Card fixture and hosted safety/Test Mode acceptance.
No hosted record or service was changed. Phase 6 remains NOT APPROVED. See
[implementation and activation gates](../../parallel-development/phase-6/P6_R06_DURABLE_PREPARATION.md).

## R04/R05 security acceptance closeout — 2026-10-26

Latest main `86e67cb` includes PR #67. R05 is **ACCEPTED for the bounded canonical
Cash Trip/payment/receipt read UI**, supported by prior owning-Rider hosted reads,
owner-attested device acceptance and fresh foreign-Rider SDK rejection. R04 stays
**PARTIAL**: new Admin list bounds/redaction checks passed, but blocked/demoted
Admin fixtures are unavailable and were not created. No successful device tests
were repeated; no financial/role/schema mutation occurred. Focused checks:
88 PASS, Analyze clean. Hosted race/over-limit limitations are recorded. Phase 6
remains **NOT APPROVED**. See
[current evidence matrix](../../parallel-development/phase-6/P6_R04_R05_SECURITY_CLOSEOUT.md).

## R05 canonical Rider Cash detail UI — 2026-10-26

From main `55b1320`, a separate Rider-home entry opens the latest owned completed
Cash Trip payment/receipt detail through existing participant RLS and authorized
RPCs. Backend-issued Payment identity feeds the existing R05 reader; independent
receipt evidence and session/version rereads guard publication. Mock history is
preserved. This bounded Cash composition has no missing discovery contract;
integrated hosted/device and foreign-Rider acceptance remain pending. R05 is
PARTIAL; Phase 6 is NOT APPROVED. No hosted test/mutation was repeated here.
See [implementation record](../../parallel-development/phase-6/P6_R05_CANONICAL_TRIP_UI.md).

## Canonical Driver Cash UI runtime wiring — 2026-10-26

From main `6de01b2` (PR #65), a distinct Driver-protected canonical Trip surface
now mounts the existing R01/R02/R03 panel and session-scoped composition. Driver
home exposes its entry only with the existing test-only compile-time gate; normal
builds stay disabled. Canonical active-Trip discovery, SDK/B1-B authority, durable
journal-before-dispatch and read-only startup/resume/explicit recovery are reused.
Recovery notifications now update the panel independently of completion state.
The mock route remains isolated. No hosted operation or flag activation occurred
in this implementation. The previously created `inProgress` fixture remains
historical setup evidence; hosted completion/receipt acceptance needs separate
authorization. Phase 6 remains NOT APPROVED. See
[runtime integration record](../../parallel-development/phase-6/P6_CANONICAL_DRIVER_CASH_UI.md).

## P6-R07 fixture preparation update - 2026-10-25

Latest inspected main is `49e5281` (PR #62), which records the owner-approved
test endpoint/Driver journal namespace mapping behind the default-off
`RIDEX_ENABLE_TEST_DRIVER_CASH` gate. The flag remains disabled; the canonical
panel is still not mounted. Read-only metadata confirms migration 027 and the
canonical Trip/Payment/Attempt/Receipt tables. Account-scoped read-only checks
found the designated Admin, approved Driver and Rider profiles, but no associated
booking, Trip, Payment or Receipt; the Driver is offline and has no vehicle. No
authenticated role tests or hosted mutations occurred. R07 fixture preparation
and blockers are in the
[R07 preparation record](../../parallel-development/phase-6/P6_R07_TEST_FIXTURE_PREPARATION.md).
R07 is prepared, not accepted; Phase 6 remains NOT APPROVED.

## Merged foundation checkpoint before PR #62 — `main` `552b0f7`

The R03 recovery-state fix has merged as PR #56 (`8b1ee51`), Admin F01/F02 read hardening as PR #58 (`3c83c78`) and Rider canonical exact-ID Cash/Card reader integration as PR #59 (`552b0f7`). Original R03 PR #55 and R01/R02 PR #54 are merged. The previously described R03 review-pending and R05 branch-local implementation entries below are historical, not current merge blockers.

R03's per-Trip evidence remains read-only; R05 still lacks a trusted backend-issued Payment ID from real Trip/history UI; R04 hosted authenticated actor acceptance is still blocked. PR #62 added the approved endpoint/namespace pair, but its compile-time activation flag remains default-off and the canonical non-mock Driver UI is not mounted. Hosted trusted Cash/receipt and Stripe runtime are not verified. **Phase 6 is not approved**. See [the merged-code closeout and remaining gates](../../parallel-development/phase-6/P6_CURRENT_CLOSEOUT_GATES_2026-10-25.md). No Phase 4/5 release gate was changed by this reconciliation.

## Current override - 2026-10-25 P6-R06 Stripe preparation

R06 implementation is **PARTIAL** on `feature/p6-r06-stripe-test-preparation`,
based on main `552b0f7`. The new `stripe-test-intent` Edge handler keeps JWT
verification enabled and independently requires an active Rider profile. Its
server-side reader scopes Payment, Trip and authorization-attempt reads to that
Rider, cross-checks exact identities, accepted Card/pending state, fare/currency,
versions and the persisted idempotency key. It accepts no client amount/status.

Production provider dispatch is hard-disabled; the entrypoint does not read Stripe
secrets. No Stripe, hosted Supabase, mutation, migration or deployment test was run.
JOD conversion rejects precision not exactly representable in Stripe minor units;
this is not approval of JOD support or an account. The historical approval is
limited to the Graduation MVP Test Mode scope. Owner approvals, isolated Payment/
attempt data and a durable cross-instance claim/reconciliation contract are still
required. Phase 8 authorization/capture and R08 secure UI remain out of scope.
See the [R06 implementation record](../../parallel-development/phase-6/P6_R06_IMPLEMENTATION.md)
and [authoritative tracker](../../parallel-development/phase-6/SPRINT_TRACKER.md).
Phase 6 remains NOT APPROVED.

## Current override - 2026-10-25 P6-R05 Rider reader integration

R05 implementation is **PARTIAL** on `feature/p6-r05-rider-payment-reader`, based
on main `3c83c78`. Cash/Card providers now use the existing canonical repository
and application-owned Supabase client only for an authenticated, unblocked Rider
whose app identity matches the pinned SDK session. Reader responses are rejected
after Rider/session changes, and Admin identity is not admitted through the Rider
reader. Nullable canonical Trip linkage is retained and presented as “Trip not yet
linked”; it is not success evidence. Authorization failure is distinct from read
failure. The demo-backed history surface remains unavailable.

The trusted Rider identity is `SessionController`/profile identity. There is no
trusted persisted Payment ID on the current booking, history, or Trip UI path:
migration 027's `user_canonical_payment_record(target_payment_id)` is exact-ID
only, while existing history and booking IDs are not Payment IDs. The app must not
derive one from those IDs. A backend-issued, Rider-scoped Payment ID associated
with the canonical Trip is required before the UI can activate. Phase 7 assigned
Trip identity and Phase 8 payment/history restoration remain dependencies. Local
focused tests and Analyze were run; no hosted financial read or R04 acceptance is
claimed. R04 remains PARTIAL and Phase 6 remains NOT APPROVED.

See the [R05 roadmap](../../parallel-development/phase-6/P6_POST_MERGE_ROADMAP.md)
and [authoritative tracker](../../parallel-development/phase-6/SPRINT_TRACKER.md).

## Current override - 2026-10-25 P6-R04 Admin hardening

Based on main `a637f5e` (PR #57). The Admin reader now checks the current,
nonblocked Admin profile before and after the canonical list RPC while pinning
the same SDK session. This prevents publication when demotion/blocking is seen
by either check; it cannot guarantee instantaneous revocation after the final
read. Canonical and Admin payment parsing now accept an explicitly null Trip
link while rejecting missing/malformed linkage and invalid financial fields.

Focused local verification: **51 tests PASS / 0 FAIL** across three payment
reader tests; Flutter Analyze **No issues found**. F01/F02 are locally
remediated but not hosted-accepted. **R04 remains PARTIAL; authenticated hosted
acceptance remains BLOCKED** by unconfirmed environment classification,
authorization and dedicated fixtures. No migration, hosted operation, full-suite
run or device test occurred; Phase 6 remains NOT APPROVED.

See [R04 evidence and findings](../../parallel-development/phase-6/P6_R04_HOSTED_RPC_VERIFICATION.md)
and the [authoritative tracker](../../parallel-development/phase-6/SPRINT_TRACKER.md).
Next: complete the hosted role/session/runtime matrix after approved identities
and fixtures are provided. Older R01-R03 handoffs below are preserved as
historical branch-local evidence.

## Current override - 2026-10-25 P6-R03 read-only recovery (PR #55 review correction)

R03 read-only local integration is implemented on
`feature/p6-r03-cash-recovery-integration`, reconciled with main `f9e6807`
after PR #54 merged. The original PR #55 was then externally merged at `34801bc`
before these local corrections were pushed; a follow-up review is required.
It adds no production financial mutation: provider creation,
app resume and explicit panel reconciliation only discover durable Driver journal
commands, read canonical Cash Trip evidence and call the existing Driver-safe
receipt summary RPC. It never completes, retries, repairs, deletes or retires a
command. The optional panel remains unmounted on the existing mock Driver route.

Local focused recovery/canonical/composition tests report **210 PASS / 0 FAIL**;
including the 5 architecture cases, the four-file focused total is **215 PASS**.
Final full non-live suite: **1,554 PASS / 0 FAIL / 2 live skips**; analyze clean.
The independent review's global success-rank concern is corrected with per-Trip
canonical/receipt evidence and separate outcomes: one verified Trip cannot hide
another Trip's unresolved, failed or unprocessed recovery. Re-review is pending.
Flutter Analyze result and limits are in the
[R03 implementation record](../../parallel-development/phase-6/P6_R03_IMPLEMENTATION.md).
The approved endpoint/namespace mapping is now recorded by PR #62, but the
default-off registry gate, journal retention/operator resolution policy, hosted
role/session/restart verification and canonical screen mounting remain open.
No hosted/runtime/device or financial outcome is claimed. R03 is PARTIAL and Phase 6
remains NOT APPROVED. See the [authoritative tracker](../../parallel-development/phase-6/SPRINT_TRACKER.md).

## Current implementation handoff - 2026-10-25 R01/R02

R01/R02 implementation merged via PR #54 at `f9e6807`, originally prepared on
`feature/p6-r01-r02-driver-cash-integration` from `fc3224c`.
Canonical Driver availability/Trip source, application-support
journal gateway, existing-owner Cash provider and bounded canonical UI seam are
implemented. The current Driver mock screen is preserved. Production activation
remains disabled by the default-off flag; PR #62 records the approved
endpoint-to-stable-namespace pair, while canonical-screen mounting remains open.
Neither task nor Phase 6
is declared complete. See the [tracker](../../parallel-development/phase-6/SPRINT_TRACKER.md)
and [implementation record](../../parallel-development/phase-6/P6_R01_R02_IMPLEMENTATION.md)
for exact status, 319 focused local PASS / 0 FAIL / 0 SKIP, clean analysis and limits.
No hosted financial operation, deployment, full-suite rerun or physical-device
acceptance occurred. Next independent implementation is R03 read-only recovery.

## Current override - 2026-10-25 Phase 6 post-merge reconciliation

PR #52 merged into `main` at `59be9b7712894c695e9c8efa580a1ffc2013bec7`
(`59be9b7`), verified after fetching origin. Superseded PRs #47/#51 were compared
and closed without merge. The authoritative workstream/status table and historical
owner verification are in [SPRINT_TRACKER.md](../../parallel-development/phase-6/SPRINT_TRACKER.md);
remaining tasks, files, dependencies and acceptance criteria are in the
[post-merge roadmap](../../parallel-development/phase-6/P6_POST_MERGE_ROADMAP.md).

Canonical reads now use migration 027's authorized RPCs; production Admin visibility
uses `admin_recent_canonical_payments` with SDK Session identity protection.
Driver Cash composition/read-only recovery and the server-only Stripe Test Mode
preparation interface are merged foundations. Driver production consumer wiring,
Rider payment reader wiring, trusted Stripe handler and secure card-entry flow
remain unfinished. Merged code does not establish hosted financial readiness.

The owner reported #52 focused 45 PASS / 0 FAIL and full 1,489 PASS / 0 FAIL /
2 SKIP; Analyze reported no issues on the preceding implementation commit.
These are historical owner-provided results, not tests executed by this audit.
No hosted Supabase/payment, Stripe credential or real-device verification was
performed. Phase 6 final approval and release readiness remain open. Earlier
Phase 4/5 gates and approved decisions are preserved. Next: R01's approved registry
and canonical context, then bounded B1-C Cash integration (R02), under its own authorization.

## Current override — 2026-10-19 Phase 5 core owner acceptance and Phase 6 continuation

This override supersedes the 2026-10-12 pending-*core evidence* statements below, without rewriting historical verification or treating owner acceptance as completion of missing gates.

- **Owner/team decision reported 2026-10-19:** the project representative confirmed that Yusuf was consulted and the team authorized acceptance of the verified Phase 5 core and continuing into Phase 6. Documented scope and exact exceptions: `docs/ai/verification/PHASE_5_OWNER_ACCEPTANCE_2026-10-19.md`.
- **Verified Phase 5 core:** real two-Rider hosted RLS, draft→quote→lock→confirm, same-key idempotency and canonical recovery; a separate Android hosted Rider A UI confirmation for JOD 13.30; Android login/session/cold-start recovery. These are owner-supplied T3 execution reports, with production canonical booking statuses cross-checked via Supabase. No payment or driver matching occurred in these test flows.
- **Post-merge UX fix:** PR #36 merged in `main` at `dd377c444669e57ba9322606fb26833b2c0e7163`. T3 reported Flutter analyze and 146 focused tests PASS and earlier full 1,293 tests (2 intentional live skips); Android profile app launched and read back the confirmed JOD 13.30 booking. The exact confirmed `Check fare status` button regression passed automated tests but was NOT live-reproduced after the pending evidence was retired.
- **Still open:** Phase 4 4.38/4.40; Phase 5 two sequential on-device bookings, authenticated multi-stop Android flow, native Google Maps rendering, hosted draft-update/invalidation check, comprehensive live fault-injection, and an explicit nonsettling storage/RPC liveness decision. These are not auto-closed by accepting the implemented core; `PHASE 4 APPROVED` and unconditional `PHASE 5 APPROVED` remain unchecked pending separate owner disposition and integration review.
- **Phase 6:** already merged P6-01/P6-03/P6-05/P6-06 PRs were reconciled in the authoritative `docs/parallel-development/phase-6/SPRINT_TRACKER.md`. P6-02/P6-07 foundations and P6-09 harness have merged components, but no invented complete financial-execution claim. P6-08 admin sanitized UI remains unconfirmed. Continue independently allowed payment foundation work from updated `main`; Phase 7/8 financial/matching execution and release remain separately gated.

## Current override - 2026-10-12 Phase 4/5 reconciliation and integration

This section supersedes older current-state statements below. Historical
verification records and results are preserved; merging code does not approve
a phase.

- Source: `codex/phase-4f-evidence-hardening`, implementation checkpoint
  `65e9bf91a237812fc4831f76cad7a6fb64869e4a`. Local and remote `main` were
  `a421bf8` at reconciliation start. The owner explicitly authorized a
  documentation commit on the source and a normal merge into `main` after
  validation. See `Plan.md` for the current implementation and exit checklists.
- Phase 4: Checkpoints 4A through 4F are approved; 4G automated tasks 4.36,
  4.37 and 4.39 passed. Task 4.38 remains owner-deferred and unchecked: no
  completed two-physical-device/equivalent Rider/Driver evidence was found.
  Task 4.40 and PHASE 4 APPROVED remain unchecked. Evidence:
  `docs/ai/verification/PHASE_4G_FINAL_VERIFICATION_2026-09-27.md` and
  `PHASE_1_5_DEVICE_AUDIT_2026-10-04.md` in the same directory. Provisional
  Phase 5 work independent of 4.38 was owner-authorized; Phase 4 was not approved.
- Phase 5: all five implementation checkpoints passed independent focused
  reviews: Pending Fare Lock Ownership, Canonical Fare Lock Recovery, Booking
  Mutation Safety Gate, Booking Confirmation Handoff, and Authorized Evidence
  Resolution and Repeat Booking. Review completion is confirmed by the owner's
  2026-10-12 instruction; implementation and tests are committed in `65e9bf9`.
  The three October 10 Phase 5 verification records remain historical slice
  evidence; their pending-review/missing-later-slice statements are superseded.
- Latest completed full automated audit (2026-10-10): 459 Flutter tests passed,
  2 intentional live authentication/role tests skipped; analysis and formatting
  clean; no confirmed blocking implementation defect. Those skips are not
  Phase 5 hosted tests. This reconciliation does not rerun or relabel historical
  hosted/device results as current end-to-end verification.
- Historical October 7 hosted/Android evidence covers route metrics, quote
  creation, fare calculation and lock only. Still unchecked: hosted Rider-RLS
  recovery/confirmation compatibility and draft update/invalidation; full
  single-stop confirmation/navigation; Booking 1 and Booking 2 both confirmed
  end to end with original state unchanged; multi-stop physical flow; controlled
  response-loss/concurrent-version tests, process restart and logout/login
  recovery; native Android map rendering and the remaining owner exit review.
- Nonsettling storage/RPC liveness needs an explicit acceptance decision or
  verification. SharedPreferences remains best-effort evidence; crash durability,
  app-data loss and cross-device/process coordination are not established.
- Phase 5 final approval remains pending. Phase 6 payments and Phase 7 matching
  and Realtime are separate future scope. No backend/dependency changes,
  deployment or Software Factory execution are part of this reconciliation.

## Previous override — 2026-10-07 Phase 5 fare verification

This section supersedes older current-state/completion statements below; their
test counts and approvals are historical evidence, not results for this patch.

- Work branch only: `codex/phase-4f-evidence-hardening`, HEAD `21fd476`.
  Main configuration was already merged in `ed64486`; this update does not edit main.
- Phase 4 task 4.38 remains deferred by the owner pending two physical devices.
  Owner authorized provisional Phase 5 work; this is not Phase 4 final approval.
- Phase 5 fare scope is **implemented and physical-device verified** (route
  calculation with distance/duration, fare quote, fare calculation, fare lock).
  Hosted `ykasivejjchupswqyxpm` has migrations `025`/`026` applied, active
  economy/comfort/xl pricing rows, deployed `places`/`fare` functions, and a
  corrected `GOOGLE_ROUTES_API_KEY` confirmed by a direct Google Routes call,
  followed by redeploys of both the `places` and `fare` Edge Functions.
  Remaining Phase 5 tails: multi-stop device leg, lost-response/concurrent
  edge cases, booking-confirmation handoff, live driver matching (Phase 7).

## Previous override — 2026-10-04 device regression audit

- Work branch only: `codex/phase-4f-evidence-hardening`, starting commit `b728f6a`.
  Main configuration was already merged in `ed64486`; this audit does not edit main.
- Phase 4 task 4.38 remains deferred by the owner pending two physical devices.
  Owner authorized provisional Phase 5 work; this is not Phase 4 final approval.
- Phase 5 was **in progress / not device-verified** at that time (superseded by
  the 2026-10-07 verification above).
- Patched search request invalidation, visible-address submission, pin fallback
  readiness, pickup Settings-resume refresh, late GPS camera centering, and new
  booking draft reset. Patched fare retry version retention, lock button/error
  handling, quote expiry refresh, per-Rider Edge Function limits, secure Places
  session-token lifecycle, and Rider fare-lock authorization and concurrency.
- Live fare locking no longer enters mock driver matching. Real matching remains
  outside this Phase 5 implementation; the UI states that limitation explicitly.
- Automated verification completed on 2026-10-06: `flutter analyze` found no
  issues; `flutter test` passed 304 tests with 2 intentional live-test skips;
  Deno passed 35 tests; and all 23 database files passed 995 assertions after a
  clean local reset. Dart and Deno formatting checks also passed.
- Physical-device verification for the 2026-10-04 hardening pass was pending
  at that time (no Android device was attached). The Phase 5 route/fare/lock
  flow has since been verified on a physical device (2026-10-07; see override
  above). Blank-map diagnosis and task 4.38 two-device checks remain open.
- Blank native map tiles remain unresolved pending device logs and Google Cloud
  key/SDK/billing/restriction checks. No credential values were changed.
- Detailed evidence, limitations and next checks:
  `docs/ai/verification/PHASE_1_5_DEVICE_AUDIT_2026-10-04.md`.

## Git Checkpoint

- Historical checkpoint source branch: `codex/phase-4f-evidence-hardening`
- Final 4D audit baseline: `18a6c77`, aligned with `origin/main` before the
  uncommitted audit corrections.
- Checkpoint 4D Driver Home UI correction: `31bc7c9`; documentation for this
  correction is being committed separately.
- Checkpoint 4D final review correction: `0e0a9e6`; documentation for this
  correction is being committed separately.
- Checkpoint 4D Driver Home UI implementation: `ab5ce59`; documentation for
  this slice is being committed separately.
- Checkpoint 4D reconnection review correction: `b7e74f7`; documentation updated
  in the separate commit following it.
- Checkpoint 4D reconnection signal wiring implementation: `610835f`;
  documentation updated in the separate commit following it.
- Checkpoint 4D network recovery implementation: `7ddc3f3`; documentation
  updated in the separate commit following it.
- Checkpoint 4D slice 2B2A implementation: `1a2bad3`; documentation updated in
  the separate commit following it.
- Checkpoint 4D slice 2B1 implementation: `c3e85ee`; review correction:
  `49d7702`; documentation updated in the separate commit following it.
- Checkpoint 4D slice 2A implementation: `3669a4d`; documentation:
  `8a2dcf0`. The worktree was clean after both commits.
- Checkpoint 4D slice 1 implementation: `4694a5e`; its documentation is
  committed as `2a37abe`. The worktree was clean after both commits.
- Current `origin/main` at the start of 4D: `300c8d5`
- Checkpoint 4A implementation: `d65a58a`, merged into `main`
- Checkpoint 4B implementation: `2359a81`, merged into `main`
- Checkpoint 4B unresolved map/GPS selection fix: `41dd2f5`, merged into `main`
- Checkpoint 4C routing implementation: `a3cdc1c`, merged into `main` through
  `300c8d5` and approved. Its verification is recorded below.

## Phase 4 Checkpoint Status

- Checkpoint 4A: **Approved.** Twenty-three focused automated cases passed, and
  the project owner reports that Omar completed every remaining physical Android,
  Maps/GPS, permission/fallback, and configuration check successfully.
- Checkpoint 4B: **Approved.** The final replacement-selection guard now blocks
  routing during map/GPS, prediction-details, and forward-geocode resolution.
  All 33 focused Flutter cases pass, and the project owner reports that Omar
  completed every remaining physical/live/configuration check successfully.
- Final full verification: `flutter analyze` found no issues;
  `flutter test --no-pub` passed 144 tests with 2 intentional skips and known
  non-failing SVG warnings.
- Checkpoint 4C: **Approved.** Focused verification passed 15 cases, the complete
  Deno Edge Function suite passed 23 cases, and the full Flutter suite passed
  144 cases with 2 intentional skips. The deployed authenticated Google route,
  physical Android polyline, service-backed distance/duration, selected
  endpoints, and endpoint-change recalculation are verified.
- Checkpoint 4D: **Approved on 2026-09-20.** Checkpoints 4E through 4G remain
  incomplete, so Phase 4 is not approved and Phase 5 must not begin.
- Checkpoint 4D slice 1: **Completed.** Commit `4694a5e` adds the Driver location
  provider-neutral availability, sample, and saved-location contracts; sanitized
  failure types; canonical Supabase availability/latest-location reads; RPC-only
  `driver_record_location` publishing; and deterministic Mock behavior. The exact
  implementation files are `lib/core/errors/driver_location_exception.dart`,
  `lib/core/models/driver_availability.dart`,
  `lib/core/models/driver_location.dart`,
  `lib/core/providers/repositories_providers.dart`,
  `lib/core/repositories/driver_location_repository.dart`,
  `lib/core/repositories/mock_driver_location_repository.dart`,
  `lib/core/services/driver_location/driver_location_service.dart`,
  `lib/core/services/driver_location/supabase_driver_location_service.dart`, and
  `test/driver_location_repository_test.dart`.
- Slice 1 verification: changed Dart files formatted; focused Driver location suite
  passed 6 tests; `flutter analyze` reported no issues; `git diff --check` and
  staged `git diff --cached --check` passed before commit.
- Slice 1 limitations: no GPS stream, tracking controller, Driver Home UI, Realtime
  subscription, matching, background behavior, lifecycle/reconnect recovery, or
  live Supabase verification. Slice 2A addressed the GPS stream boundary below;
  Slice 2B follows with the Riverpod tracking controller, ordering, lifecycle,
  reconnect, and recovery tests.
- Checkpoint 4D slice 2A: **Completed.** Commit `3669a4d` adds the separate
  provider-neutral foreground `DriverGpsStreamService`, `DriverLocationFix`
  model, and `GeolocatorDriverGpsStreamService` adapter. The adapter maps point,
  device timestamp, and available accuracy, heading, and speed; drops invalid
  coordinates; omits invalid optional measurements; sanitizes provider stream
  errors; and propagates cancellation. The existing one-shot Rider location
  service is unchanged. No Riverpod controller, backend publishing, Driver Home
  UI, Realtime, background permissions, or matching was added.
- Slice 2A verification: changed Dart files formatted; focused test
  `test/driver_gps_stream_service_test.dart` passed 4 tests covering mapping,
  invalid fixes, stream errors, and cancellation; `flutter analyze` reported no
  issues; staged diff check passed before commit.
- Slice 2A limitation: no tracking controller, ordering, lifecycle, reconnect,
  canonical recovery, UI, or live Supabase verification. Slice 2B1 and 2B2A
  addressed the controller and foreground lifecycle foundations below; network
  and Realtime reconnect/recovery entry point is recorded below.
- Checkpoint 4D slice 2B1: **Completed.** Commit `c3e85ee` adds the Riverpod
  Driver tracking controller with explicit start/stop, canonical availability
  and latest-location reads before owning one foreground stream, ordered
  sequential publication, sequence values above the saved maximum, and
  missing-accuracy/older-timestamp filtering. It allows one publish at a time
   and stops on publish failure without blindly retrying a rejected sequence.
   No UI, app lifecycle, reconnect, Realtime, background tracking, or matching
   was added. Review correction commit `49d7702` carries the canonical active
   Trip ID into `onTrip` samples and invalidates unfinished starts and queued
   work across Stop, disposal, and later tracking sessions.
- Slice 2B1 verification: changed Dart files formatted; focused test
  `test/driver_tracking_controller_test.dart` passed 9 tests covering
  eligibility, start/stop, `onTrip` publishing, pending-start invalidation,
  duplicate starts, sequence ordering, invalid/stale fixes, publish failure,
  and queued-work invalidation across restart; `flutter analyze` reported no
  issues; staged diff check passed before the correction commit.
- Slice 2B1 limitation: lifecycle handling, reconnect, canonical recovery, UI,
  and live Supabase verification remain unimplemented. Slice 2B2A addressed
  lifecycle handling below; network and Realtime recovery is recorded below.
- Checkpoint 4D slice 2B2A: **Completed.** Commit `1a2bad3` adds the testable
  lifecycle boundary and foreground background/resume handling. Background
  entry cancels the GPS stream and invalidates pending work while preserving
  deliberate tracking intent; foreground return re-reads canonical
  availability/latest location before resuming one stream. Explicit Stop and
  sign-out clear intent, and repeated resumes do not duplicate streams. Session
  sign-out now stops tracking before authentication sign-out. No UI, network or
  Realtime reconnect, background permission, or matching was added.
- Slice 2B2A verification: changed Dart files formatted; focused test
  `test/driver_tracking_controller_test.dart` passed 13 tests, including
  background/resume, repeated resume, Stop while backgrounded, and sign-out;
  `flutter analyze` reported no issues; staged diff check passed before commit.
- Slice 2B2A limitation: network and Realtime reconnect/recovery, UI, live
  Supabase verification, background permissions, and matching remain
  unimplemented. Network recovery and reconnection signal wiring are addressed
  below; Driver Home UI remains next.
- Checkpoint 4D network recovery: **Completed.** Commit `7ddc3f3` adds the
  testable `recoverAfterConnectivity()` entry point. After publish/network
  failure it cancels the old stream while preserving deliberate tracking intent,
  re-fetches canonical availability/latest location, derives the next sequence,
  and opens one replacement foreground stream without replaying failed samples.
  Repeated recovery and recovery after Stop, sign-out, backgrounding, or
  disposal are ignored. No connectivity package, Realtime subscription, UI,
  background tracking, or matching was added.
- Network recovery verification: changed Dart files formatted; focused test
  `test/driver_tracking_controller_test.dart` passed 16 tests, including higher
  canonical sequence recovery, repeated recovery signals, and Stop during
  recovery; `flutter analyze` reported no issues; staged diff check passed
  before commit.
- Network recovery limitation: Driver Home UI and live Supabase verification
  remain unimplemented. Reconnection signal wiring is addressed below;
  background permissions and matching remain unimplemented.
- Checkpoint 4D reconnection signal wiring: **Completed.** Commit `610835f`
  adds a disposable, testable connection-status boundary, a no-op Mock
  implementation, and a Supabase adapter that owns one lightweight Realtime
  channel while tracking is requested. Initial subscription is not recovery;
  disconnect/error followed by successful resubscription invokes
  `recoverAfterConnectivity()` once. Stop, sign-out, backgrounding, and
  disposal remove the channel. No `driver_locations` changes subscription,
  dependency, UI, background permission, or matching was added.
- Reconnection wiring verification: changed Dart files formatted; focused test
  `test/driver_tracking_controller_test.dart` passed 21 tests, including
  disconnect/reconnect, repeated status events, Stop while disconnected,
  background/resume, cleanup, canonical recovery, and duplicate-stream guards;
  `flutter analyze` reported no issues; staged diff check passed before commit.
- Reconnection wiring review correction: **Completed.** Commit `b7e74f7` makes
  connection events generation-bearing, clears pending recovery on intentional
  disconnects, and ignores late callbacks from removed channels or old tracking
  sessions. A new session's initial subscription cannot trigger recovery.
- Reconnection correction verification: the focused
  `test/driver_tracking_controller_test.dart` suite passed 22 tests, including
  Stop/restart, background/resume, late removed-channel status, and genuine
  disconnect/reconnect; `flutter analyze` reported no issues; staged diff check
  passed before commit.
- Reconnection wiring limitation: live Supabase verification, background
  permissions, and matching remain unimplemented. The Driver Home tracking UI
  slice is completed below; reconnection behavior was not reworked or
  re-verified as part of that UI slice.
- Checkpoint 4D Slice 3: **Completed.** Commit `ab5ce59` adds a separate Driver
  location-sharing card to `DriverHomeScreen` with Start and Stop controls. The
  existing foreground permission flow runs only after Start is tapped. The card
  presents stopped, starting, sharing, and unavailable states, sanitized
  permission/backend messages, and the age of the last server-confirmed
  location from the controller's canonical `received_at` value. The existing
  session-local online switch remains explicitly Mock presence and independent
  from real location sharing. Focused widget coverage is in
  `test/driver_home_location_sharing_test.dart`.
- Slice 3 verification: changed Dart files formatted; focused
  `test/driver_home_location_sharing_test.dart` passed 4 tests; `flutter analyze`
  reported no issues; `git diff --check` passed. The completed reconnection
  suite was intentionally not rerun for this UI-only slice.
- Slice 3 next step: Checkpoint 4D final security/architecture review, full
  non-live regression verification, and supported physical/authenticated Driver
  tracking verification. Checkpoint 4E must not start from this slice.
- Slice 3 correction: **Completed.** Commit `31bc7c9` adds the lifecycle-derived
  `Paused` status when requested tracking is stopped for app backgrounding. Stop
  now publishes its stopped state before asynchronous cleanup and captures the
  connection before awaiting cancellation, fixing the provider-disposal race.
  The widget test taps Stop, waits for the controller to reach `stopped`, checks
  that demo presence is unchanged, and covers the paused background state.
- Slice 3 correction verification: focused
  `test/driver_home_location_sharing_test.dart` passed 5 tests; `flutter analyze`
  reported no issues; formatting and `git diff --check` passed. The reconnection
  suite was not rerun.
- Checkpoint 4D final approval review on 2026-09-17: **Automated blockers
  corrected; physical/live approval was still pending at that time.** The review began on the clean
  `codex/phase-4d-driver-location` worktree and confirmed the intended
  authorization/RPC boundary, canonical availability checks, sequence recovery,
  single-stream/publisher ownership, Stop/sign-out/background cleanup,
  reconnect recovery, and separate Driver Home sharing status. No 4E or later
  scope was added or reviewed. The controller now rejects a fix unless its
  `recordedAt` is strictly after `_latestRecordedAt`; equal-timestamp coverage
  was added. The obsolete background expectation now checks `paused`, and the
  Driver Home map test scrolls its `ListView` to the shared map before checking
  the overridden `fake-google-map`; production map code was not changed because
  the map path is intact.
- Final review correction verification: the three affected suites passed 35
  tests; `dart format --output=none --set-exit-if-changed lib test` passed with
  183 files checked and 0 changed; `flutter analyze` passed with no issues; and
  full non-live `flutter test` passed 180 tests with 2 intentional live-Supabase
  skips. Known non-failing `flutter_svg` unsupported `<filter>` warnings
  appeared.
- That 2026-09-17 review left physical-device and authenticated Supabase checks
  outstanding. They were completed later and are recorded in the final approval
  entry below.
- Verification attempt on 2026-09-17 found the Android toolchain installed, but
  `flutter devices` listed only Windows, Chrome, and Edge; no physical Android
  device or emulator was available. `adb devices -l` could not run because `adb`
  is not on PATH. `flutter doctor -v` otherwise reported a healthy Android
  toolchain. No device permission, Start/Stop, physical background/resume,
  canonical-write, reconnect, or unauthorized-write check was performed.
- The same attempt found no `SUPABASE`, `RIDEX`, `ANDROID`, or `ADB` environment
  variables. No credential values were displayed. The live command
  `flutter test --no-pub test/live_supabase_auth_test.dart
  test/live_supabase_role_state_test.dart` completed with both tests skipped
  because `SUPABASE_URL` and `SUPABASE_PUBLISHABLE_KEY` were absent. No
  authenticated Supabase 4D check was performed.
- The Android manifest currently declares coarse/fine foreground location only;
  it does not declare background-location permission. App background/resume can
  therefore be checked only as foreground-stream cancellation and resume, not as
  continuous OS-background tracking.
- Required next prerequisites are an authorized Android device visible as
  `device` through `adb`/`flutter devices`, a hosted Supabase project with
  migrations `001` through `022`, local uncommitted publishable URL/key
  `--dart-define` values, an approved non-blocked Driver with vehicle and
  availability, and a separate Rider or pending/blocked account for rejection.
  The manual sequence is documented in the 4D verification-attempt section of
  `Plan.md`: permission then Start/Stop, canonical sequence/timestamp inspection,
  app background/resume, connectivity recovery, and negative RPC/no-row checks.
- Checkpoint 4D final approval on 2026-09-20: **Approved.** The project owner
  reported that all physical/live checks passed: Android startup/login,
  permission timing, real GPS sharing with canonical sequence/timestamp growth,
  hosted persistence, Stop, foreground lifecycle recovery, network/reconnection
  recovery, and Rider rejection with HTTP 403 / SQLSTATE 42501 and no inserted
  row. The final audit also corrected connection-start stream cleanup and made a
  stale-sequence rejection automatically re-fetch canonical state before
  restarting one stream.
- Final 4D verification: 69 focused 4D/Driver/location/session tests passed;
  full non-live `flutter test --no-pub` passed 184 tests with 2 intentional live
  skips; `flutter analyze --no-pub` found no issues; Dart formatting checked 183
  files with 0 changes; and `git diff --check` passed apart from line-ending
  warnings on pre-existing generated desktop plugin files. Known non-failing
  `flutter_svg` `<filter>` warnings appeared.
- Scope remains narrow: 4D provides foreground Driver location sharing and
  recovery. Tasks 4.24 through 4.30 and the Checkpoint 4E approval are recorded
  below; matching, Rider live-trip tracking, and continuous OS-background
  location remain later work.
- Checkpoint 4E task 4.24: **Completed and verified on 2026-09-22.** The existing
  4D architecture and canonical Driver-location state are preserved. It adds
  movement filtering; the controller suppresses unchanged location content and
  coalesces queued callbacks to the latest pending meaningful fix while
  retaining one ordered publisher; and the Driver Home tracking watch is
  isolated to the sharing card so confirmed writes do not rebuild the whole
  screen/map. Focused fakes assert a maximum of one active GPS subscription
  across duplicate starts and reconnect recovery.
- Task 4.24 verification: the GPS service/controller suites passed 32 tests,
  the Driver Home sharing suite passed 5 tests, and `flutter analyze --no-pub`
  found no issues. At that task boundary, state-dependent cadence and tasks 4.25
  through 4.30 remained incomplete.
- Checkpoint 4E task 4.25: **Completed and verified on 2026-09-22.** A centralized
  provider-neutral policy maps canonical `DriverAvailabilityState`: `onTrip`
  selects high accuracy, a 10-meter movement filter, and a 5-second minimum
  accepted-update interval; `available` and `reserved` select medium accuracy,
  a 25-meter movement filter, and a 20-second minimum interval. Start, resume,
  and recovery use existing canonical reads. Explicit canonical synchronization
  coalesces concurrent requests into at most one trailing read, retains an
  unchanged profile, and cancels a changed stream before opening one replacement
  without reconnecting or duplicating subscriptions. Reconnect recovery is
  deferred until synchronization completes, and sync requests arriving during
  start/recovery run after that canonical setup finishes. Explicit sync ignores
  ineligible states, leaving automatic offline-state stopping to task 4.26.
- Task 4.25 verification: the GPS service/controller suites passed 47 tests, the
  Driver Home sharing suite passed 5 tests, and `flutter analyze --no-pub` found
  no issues. At that task boundary, tasks 4.26 through 4.30 and the Checkpoint 4E
  approval gate remained incomplete. No polling, Realtime availability
  subscription, automatic offline-state monitoring, state-based stopping,
  broader resource policy, accuracy-resilience, UI-state, or error-policy work
  was implemented.
- Checkpoint 4E task 4.26: **Completed and verified on 2026-09-24.** Explicit
  canonical synchronization now stops all owned tracking resources for
  `offline`, missing, or otherwise ineligible availability. It invalidates
  queued location work, cancels GPS, disconnects the tracking channel, and
  reports a sanitized ineligible state while preserving explicit sharing intent
  and latest canonical location metadata. A later explicit eligible sync
  re-reads canonical sequence state, reconnects, and starts the existing
  state-appropriate profile. Lifecycle, explicit Stop/sign-out, recovery
  ordering, write coalescing, and the one-active-subscription invariant remain
  intact. No polling or Realtime availability subscription was added.
- Task 4.26 verification: the GPS service/controller and Driver Home sharing
  suites passed 58 tests; `flutter analyze --no-pub` found no issues; the full
  `flutter test --no-pub` suite passed 208 tests with 2 intentional live-test
  skips; and `git diff --check` passed. At that task boundary, tasks 4.27 through
  4.30 and the Checkpoint 4E approval gate remained incomplete.
- Checkpoint 4E task 4.27: **Completed and verified on 2026-09-24.** The
  provider-neutral tracking configuration now owns the complete device/write
  resource policy. `available` uses low accuracy, a 50-meter device/write
  threshold, a 30-second minimum cadence, and a two-minute maximum silence;
  `reserved` uses medium accuracy, 25 meters, 20 seconds, and one minute;
  `onTrip` preserves high accuracy, 10 meters, and five seconds, with a
  15-second maximum silence. The controller suppresses sub-threshold movement
  and measurement-only jitter using provider-neutral great-circle distance.
  Maximum-silence updates consume only fixes emitted by the existing stream, so
  no timer, polling, extra canonical read, or additional subscription was added.
  Existing write coalescing, ordering, recovery, and shutdown behavior remains
  intact.
- Task 4.27 verification: the GPS service/controller and Driver Home sharing
  suites passed 62 tests; `flutter analyze --no-pub` found no issues; the full
  `flutter test --no-pub` suite passed 212 tests with 2 intentional live-test
  skips; and `git diff --check` passed. At that task boundary, tasks 4.28 through
  4.30 and the Checkpoint 4E approval gate remained incomplete.
- Checkpoint 4E task 4.28: **Completed and verified on 2026-09-24.** A
  provider-neutral validation policy now rejects missing accuracy, readings
  outside the existing 15-minute-old/5-minute-future RPC window, non-advancing
  source timestamps, and relative accuracy regressions that cannot establish
  movement beyond their own uncertainty radius. No global accuracy cutoff was
  introduced. Rejected fixes do not mutate the last valid accepted/canonical
  reference or queued work, and later valid fixes recover normally. Ordered,
  generation-scoped publishing prevents an older callback from replacing a
  newer queued fix. Additive migration `024` rejects non-advancing
  `recorded_at` under the existing per-Driver RPC lock, closing cross-session
  ordering races without changing the RPC signature.
- Task 4.28 verification: 74 focused validation/GPS/controller/repository/Driver
  Home tests passed; `flutter analyze --no-pub` found no issues; the full
  `flutter test --no-pub` suite passed 218 tests with 2 intentional live-test
  skips; and `git diff --check` passed. The pgTAP ordering regression could not
  run locally because no Docker engine or Docker Desktop executable is
  available; both `npx supabase test db` and local stack startup were attempted.
  Task 4.29 is completed below; task 4.30 and the Checkpoint 4E approval gate
  remain incomplete.
- Checkpoint 4E task 4.29: **Completed and verified on 2026-09-24.** Existing
  `CurrentLocationState`, `RouteState`, and `DriverTrackingState` authorities now
  expose typed loading, GPS unavailable, permission denied, location not found,
  route unavailable, and network failure outcomes. Temporary one-shot GPS
  failures preserve a previously granted point, same-request route retries
  retain their prior result as non-ready map context, and Driver network loss
  preserves the last confirmed server timestamp. Permission denial and changed
  route endpoints still invalidate unusable prior data.
- Task 4.29 recovery behavior: connection failure exposes a network state,
  cancels foreground GPS, and reuses the existing canonical reconnect path.
  Recovery still owns at most one GPS subscription. Map, pickup, route, and
  Driver Home feedback provides clear retry or settings actions. No parallel
  state owner, polling, new canonical subscription, task 4.30-wide error-policy
  refactor, matching, Rider live-trip tracking, or background tracking was
  added. At this task boundary, task 4.30 and the Checkpoint 4E approval gate
  remained incomplete; both are completed below.
- Task 4.29 verification: 95 focused location/route/GPS/tracking/Driver Home
  tests passed; `flutter analyze --no-pub` found no issues; the full `flutter
  test --no-pub` suite passed 225 tests with 2 intentional live-test skips; Dart
  formatting checked 185 files; and `git diff --check` passed with line-ending
  warnings only. Known non-failing `flutter_svg` `<filter>` warnings appeared.
- Checkpoint 4E task 4.30: **Completed and verified on 2026-09-24.** An
  injectable provider-neutral `AppErrorReporter` now keeps internal diagnostics
  separate from application state and UI. Its default implementation reports
  raw errors and available stacks only in debug builds and is a release no-op.
  Location, place, route, Driver GPS/location/Realtime, map configuration and
  camera, cleanup, and navigation boundaries report technical failures before
  retaining existing typed failures and fixed RideX copy. Reporter references
  are captured during provider construction so late auto-dispose failures remain
  diagnosable without reading a disposed Riverpod reference.
- Task 4.30 containment: map camera futures, Driver stream cancellation, and
  Realtime disconnect/disposal failures are contained. Navigation no longer
  renders raw `GoRouterState.error`. Canary tests containing a provider URL,
  key-like token, HTTP payload, SDK/exception names, and stack-like content
  verify raw details reach only the injected test reporter and do not enter
  current-location, place, route, or Driver state or rendered error feedback.
- Task 4.30 verification: 143 focused location/place/route/map/GPS/tracking/
  navigation tests passed; `flutter analyze --no-pub` found no issues; the full
  `flutter test --no-pub` suite passed 235 tests with 2 intentional live-test
  skips; and Dart formatting completed. Known non-failing `flutter_svg`
  `<filter>` warnings appeared.
- Checkpoint 4E: **Approved on 2026-09-24.** Focused and full regression evidence
  confirms one active GPS subscription, canonical-state frequency control and
  shutdown, reduced device/network/backend work, isolated map rebuilds,
  stale/out-of-order rejection, canonical-state preservation through temporary
  failures, safe user-facing errors, and passing relevant tests. Matching, Rider
  live-trip tracking, and continuous OS-background location remain later work.
- Checkpoint 4F: **Approved on 2026-09-27.** Tasks 4.31 through 4.35 are
  complete. The targeted architecture-boundary regression suite confirms that
  provider-neutral models and feature UI do not import Google Maps, Geolocator,
  or Supabase SDKs; approved adapter and composition boundaries remain explicit;
  route contracts retain provider-neutral geometry, distance, and duration; and
  Driver location contracts retain sequence, timestamps, accuracy, movement
  metadata, availability, and trip association. The formal evidence is in
  `docs/ai/verification/PHASE_4F_ARCHITECTURE_READINESS_2026-09-27.md`.
  Checkpoint 4G automated gates are recorded below; final approval remains
  incomplete, so Phase 5 must not begin.
- Checkpoint 4G automated gates: **Completed on 2026-09-27.** The focused
  regression command passed 175 tests. Existing location, place, route, map,
  Rider/Driver flow, GPS, network, reconnection, repository, provider, and
  controller suites were reused. Two genuinely missing cases were added: the
  three-test `BookingDraft`/`MockTrip`/`DriverLocation` contract suite and the
  one-test current-location loading widget regression. The repository has no
  `BookingRequest` Flutter API, so no fabricated API or test was added. Existing
  Rider/Driver flow tests provide the applicable integration-equivalent coverage,
  so no new integration framework was introduced. A small test-only timing
  stabilization drained pending place-search work before the existing
  auto-dispose assertion; production behavior was unchanged.
- Checkpoint 4G approval limitation: **Not finally approved.** Task 4.38 remains
  incomplete because this checkpoint has no new evidence from two physical
  devices or equivalent Rider/Driver environments. Phase 4 must not be marked
  finally Approved and Phase 5 must not begin.
- Migration `024_guard_driver_location_recorded_at.sql`: **Verified and deployed
  on 2026-09-27.** Evidence-hardening commit `f1d34e8` separates provider
  adapters/composition, strengthens directive and credential boundaries,
  removes generated `supabase/.temp` metadata from Git, corrects the `011`
  transaction-timestamp regression, and makes the `016` concurrency harness use
  the portable Supabase Docker-network `db:5432` endpoint. Local reset through
  `024` passed; database tests `004` through `023` passed sequentially with 928
  assertions; database lint returned no errors; the hosted dry-run listed only
  migration `024`; deployment succeeded; and remote migration status confirms
  local `024` equals remote `024`. The Supabase CLI directory-wide command is
  not a valid aggregate result for this suite because its shared database lets
  fixture-heavy files interfere; isolated sequential execution is authoritative.
- Detailed evidence:
  `docs/ai/verification/PHASE_4AB_FINAL_VERIFICATION_2026-09-14.md`
  and `docs/ai/verification/PHASE_4C_IMPLEMENTATION_VERIFICATION_2026-09-16.md`

The Rider V2 sections below describe the accepted historical UI scope. Their
original exclusions do not override the newer Phase 4 status above.

## Completed Phases

| Commit | Completed phase |
|---|---|
| `781b437` | Urban Aurora theme, semantic tokens, dark mode, and motion |
| `a015caa` | Shared RideX V2 components, SVG runtime assets, and native map painter |
| `eed7155` | Rider authentication, real email flow, and mock-only phone/OTP |
| `5327cb7` | Rider home and destination-first booking flow |
| `b31ec2f` | Rider search, trip lifecycle, cancellation, completion, and rating |
| `9021f6a` | Rider trip history, repository-backed details, filters, and rebooking |
| `f3a35aa` | Repository-backed rider profile, disabled previews, and real sign-out |
| `96d7db9` | Rider notifications, session-local preferences, settings, and driver preservation |
| `a39aeee` | Responsive, accessibility, route, provider, theme, and driver regression pass |
| `f4e0371` | Official Plus Jakarta Sans static fonts, license, weight mappings, and asset verification |
| `b5dc11c` | Final Rider V2 documentation reconciliation, visual audit, and cleanup |
| `33a882e` | Pre-merge Phase 1: database authorization boundary |
| `687bcd2` | Pre-merge Phase 2: three-role Flutter domain and trusted session |
| `3331e70` | Pre-merge Phase 3: public Rider authentication flow and router guards |
| `10c4a30` | Pre-merge Phase 4: light-first visual correction |
| `51c5a5d` | Pre-merge Phase 5: responsive and accessibility hardening |
| `67b2b74` | Pre-merge Phase 6: final verification, documentation, and handoff assessment |

**Do not redo, replace, or restart these completed phases.** Rider V2 has no remaining implementation checkpoint.

## Verification Status

Final Phase 6 verification on July 28, 2026:

- `dart format lib test`: 119 files checked, 0 changed.
- Focused authentication, public-role, route-guard, light-first theme, responsive/accessibility, Driver-regression, and migration-contract command: 40 tests passed.
- `flutter analyze`: no issues found.
- Full non-live `flutter test`: 67 tests passed with 2 intentional live Supabase skips.
- The test suite logs non-failing `flutter_svg` warnings for unsupported SVG `<filter>` elements.
- Local Supabase verification passed: `npx supabase@latest db reset --local` completed, and all 29 assertions in `supabase/tests/database/004_role_authorization_boundary.test.sql` passed with `npx supabase@latest test db`.
- `flutter analyze`: no issues found.
- Full non-live `flutter test`: 67 tests passed with 2 intentional live Supabase skips.
- The local Supabase stack was stopped after verification. No Supabase linking, remote query, remote SQL, migration application, `db push`, deployment, or service-role operation was performed.

## Rider V2 Final Handoff

Rider V2 implementation, documentation, visual comparison, verification, and cleanup are complete. No Rider V2 implementation checkpoints remain. The branch has not been pushed or merged and no Pull Request has been opened; those actions require explicit approval.

The complete `origin/main...HEAD` diff was reviewed across 120 tracked files, including the final documentation changes. It adds no HTML embedding, WebView, map SDK, generated Open Design metadata, credentials, machine-specific paths, reference edits, or unrelated product changes. The only Driver-specific product diff is regression coverage. Ignored local Flutter/build metadata contains machine paths but is not part of the feature diff and remains untracked. Existing tracked files under `supabase/.temp/` predate this branch, contain project linkage metadata but no discovered secret, and were preserved as unrelated baseline state.

`git diff --check origin/main...HEAD` reports the official `assets/fonts/OFL.txt` trailing space at line 21. That source formatting is intentionally preserved because changing it would invalidate the verified official license-file hash.

Role and route audit confirms that public signup, phone OTP, and demo entry are Rider-only; trusted profile data determines Rider, Driver, or Admin routing; blocked and malformed profile states fail closed; and Rider, Driver, and Admin route policies remain separated. `RideXApp` is light-first while the explicit dark theme remains available.

Migration deployment order is `001_create_users_and_profiles.sql`, then `002_enable_rls_and_policies.sql`, then `003_create_auth_signup_trigger.sql`, then `004_enforce_role_authorization_boundary.sql`. Migration `004` must not be deployed until its local pgTAP suite passes. Remote deployment remains outside this checkpoint.

## Visual Comparison

The final audit compared the native Flutter screens with `RIDEX-V2-DESIGN.md`, the rider gallery, brand board, system CSS, JavaScript screen definitions, structural token JSON, and identity assets under `references/UI/`. The implementation preserves the Urban Aurora palette and semantics, bundled typography, light/dark themes, identity, destination-first flow, provider-owned state, responsive foundations, and native component strategy.

Accepted implementation deviations from the conceptual gallery:

- The native `CustomPainter` map is intentionally illustrative and less geographically detailed than the gallery; no live map, GPS, routing, geocoding, or tracking was introduced.
- Authentication, searching, map markers, vehicle cards, navigation, and completion surfaces use simplified native compositions rather than pixel-identical HTML/CSS layouts.
- Deterministic demo controls and limitation messages remain visible where production integrations do not exist.
- Completion and rating remain separate approved routes, and driver screens retain their existing visual presentation.
- Launcher and platform resource branding remains deferred by approved decision.

These deviations do not replace provider, repository, routing, session, authentication, sign-out, or driver behavior and do not fabricate backend capabilities.

## Pre-Merge Correction Sequence

A new six-checkpoint pre-merge correction sequence is active under `docs/ai/plans/PRE_MERGE_ROLE_THEME_CORRECTIONS.md`. It corrects the production role boundary, three-role Flutter architecture, public authentication flow, light-first presentation, and responsive/accessibility coverage without reopening completed Rider V2 scope or deferred integrations.

### Completed Pre-Merge Checkpoints

- Phase 1, database authorization boundary: `33a882e`.
- Migration `004_enforce_role_authorization_boundary.sql` makes public signup Rider-only, safely backfills missing role profiles, reasserts least-privilege client grants, and adds guarded Admin Driver-promotion and approval RPCs.
- The migration preserves existing roles, blocked values, Driver approval values, and existing profile rows. Missing Driver profiles are added as pending.
- A 29-assertion local pgTAP suite covers malicious signup metadata, direct mutation denial, Admin and blocked-Admin behavior, Driver promotion/approval/rejection, grants, and function hardening.
- Phase 2, three-role Flutter domain and session: `687bcd2`.
- `RideRole` now strictly parses Rider, Driver, and Admin. Missing or malformed user and Driver profile data produces a fail-closed `profileError` session instead of defaulting to Rider or pending Driver.
- Sign-in no longer accepts a caller-selected role. Public signup, phone OTP, and demo contracts are Rider-only, while exact mock Rider, Driver, and Admin credentials remain isolated inside `MockAuthRepository` with no email-pattern inference.
- Driver approval parsing is strict, blocked users retain priority over role state, and existing approved/pending/rejected Driver and sign-out behavior remains preserved.
- Phase 3, public authentication flow and router guards: `3331e70`.
- The public Rider/Driver selector and its state are removed. Onboarding Continue and Skip open the shared sign-in flow, and public signup explicitly creates a Rider account.
- Explicit route policies protect public, Rider, Driver, Admin, shared, application-status, blocked, and profile-error destinations. Admin and profile-error states have honest protected placeholder behavior.
- Phase 4, light-first visual correction: `10c4a30`.
- `RideXApp` now defaults to `ThemeMode.light` regardless of device dark mode while preserving `AppTheme.dark()` for a future explicit preference.
- Ordinary application surfaces use the approved Urban Aurora light semantics. Intentional midnight branded panels use scoped `RideXTheme` roles rather than scattered colors, preserving Rider and Driver presentation.
- Phase 5, responsive and accessibility hardening: `51c5a5d`.
- Expanded Rider coverage validates 320x568, 360x800, 375x667, 390x844, 430x932, phone landscape, and 600/800px tablet layouts; 1.0, 1.3, and 2.0 text scales; reduced motion; keyboard-open sign-in; target sizes; semantics; focus; short-screen scrolling; and sensible tablet bounds.
- Home availability now wraps status text and gives its vehicle cards sufficient large-text height. Destination route fields gain sufficient large-text height without changing booking state or behavior.

Phase 1 verification on July 24, 2026:

- `dart format test/supabase/role_authorization_migration_test.dart`: 1 file formatted.
- `flutter test test/supabase/role_authorization_migration_test.dart`: 4 tests passed.
- `flutter analyze`: no issues found.
- `git diff --cached --check`: passed before the implementation commit.
- The pgTAP suite could not execute locally because Supabase CLI is not installed and Docker Desktop's Linux engine remained stopped/unavailable with HTTP 500 responses. The suite must run against a local Supabase stack before migration deployment.
- No Supabase project linking, reset, remote query, remote SQL, migration application, `db push`, or service-role operation was performed.

Phase 2 verification on July 24, 2026:

- Targeted `dart format` completed for all 25 Phase 2 implementation and test files with no outstanding formatting changes.
- `flutter test test/auth_domain_session_test.dart test/auth_v2_test.dart test/role_selection_test.dart test/session_route_guards_test.dart`: 21 tests passed.
- `flutter test test/driver_accept_trip_test.dart`: 1 Driver regression test passed.
- `flutter analyze`: no issues found.
- `flutter test`: 59 tests passed with 2 intentional live Supabase skips.
- The suite retains the known non-failing `flutter_svg` warnings for unsupported SVG `<filter>` elements.
- `git diff --cached --check`: passed before the implementation commit.
- No Supabase project linking, reset, remote query, remote SQL, migration application, `db push`, or service-role operation was performed.

Phase 3 verification on July 24, 2026:

- `flutter test test/session_route_guards_test.dart test/onboarding_navigation_test.dart test/role_selection_test.dart test/auth_v2_test.dart test/driver_accept_trip_test.dart`: 20 tests passed.
- `flutter analyze`: no issues found.
- `flutter test`: 63 tests passed with 2 intentional live Supabase skips.
- The suite retains the known non-failing `flutter_svg` warnings for unsupported SVG `<filter>` elements.

Phase 5 verification on July 24, 2026:

- `flutter test test/rider_v2_adaptive_accessibility_test.dart test/driver_accept_trip_test.dart`: 10 tests passed.
- `flutter analyze`: no issues found.
- `flutter test`: 67 tests passed with 2 intentional live Supabase skips.
- The suite retains the known non-failing `flutter_svg` warnings for unsupported SVG `<filter>` elements.

## Final Pre-Merge Assessment

All six approved pre-merge phases are complete. Phase 6 completed the final diff audit, documentation reconciliation, formatting, focused verification, analysis, full non-live test run, and local pgTAP verification. The pgTAP merge blocker is resolved. The branch is ready for Pull Request review after explicit user approval to open one. No push, merge, deployment, or Pull Request was performed.

## Font Status

Plus Jakarta Sans Regular 400, Medium 500, SemiBold 600, Bold 700, and ExtraBold 800 are bundled under `assets/fonts/` with the official `OFL.txt`. Flutter declares each static weight under the `Plus Jakarta Sans` family, and focused tests verify the files load and representative theme styles use the intended family and weights. No substitute fonts or `google_fonts` dependency were added.

## Known Limitations

Phone OTP, Rider live-trip location, booking/history persistence,
card payments, promotions, rewards, calls/messages, safety services, saved-place
persistence, notification delivery/persistence, and rating persistence are not
production integrations. Google Maps/GPS, place search, and routing foundations
now exist, and Checkpoints 4A through 4D are approved. Trip History remains
Mock-backed with static sample endpoints; GPS optimization and Rider live-trip
tracking remain later Phase 4 work.
Notification read state, preferences, booking drafts, active trips, and driver
availability are session-local and reset on sign-out. Unsupported behavior must
remain explicit demo, session-local, disabled, or Coming soon behavior.

## Phase 7 final local integration follow-up (2026-11-12)

From main `55340287f33226762f47b95ad720318e71642198`, isolated branch
`feature/moath/p7-final-integration` connects B10 to explicit nonrelease trusted
build composition, independently gated B07/B08 accept/decline and a native
exclusive persistent replay barrier. Rider Searching adds bounded foreground
read-only assignment recovery without a Realtime requirement. Existing canonical
repositories, participant tracking and backend contracts remain the authority.
See `docs/ai/verification/P7_FINAL_LOCAL_INTEGRATION.md` for verification, review,
file changes, procedure and exact blockers. Live E2E remains BLOCKED / NOT RUN:
no target, fixture, credential access, hosted writes or APK replacement approved;
proposed Driver still onTrip, stored GPS stale, publication empty and pg_cron absent.
No hosted/device mutations, deployment, financial operations, push or PR occurred.

## Sustained Driver GPS runtime follow-up (2026-11-12)

GPS patch is isolated on `fix/moath/sustained-driver-gps`, based on merged main
`ca3e59d5de2dd99b63c6de0a3fce5df57e8f3718`. It preserves the existing publisher,
adds bounded foreground genuine observations, removes stationary starvation and
ages actual canonical evidence in Home. Final debug Driver APK 4007 was installed
with data/session preservation; Rider APK 4003 is unchanged. Final stationary
verification spans 216.566 seconds, sequences 127 through 142, all 11 samples at
5 m accuracy and within Matching freshness. GPS-off evidence becomes ineligible
without a native settings dialog; the UI correctly shows UNAVAILABLE and ages.

Final focused tests: 87 pass. Full serial suite: 2,782 pass, 0 failures, 4 intentional
live skips. Scoped analysis clean; full analysis retains 20 inherited diagnostics.
Astra High final follow-up APPROVE with no blockers. See
`docs/ai/verification/P7_SUSTAINED_DRIVER_GPS_FIX.md` for runtime/lifecycle results,
review findings, build identity and remaining Rider login dependency. The earlier
Phase 7 approval blockers above describe the historical local integration task;
the owner has since authorized this test project, Driver recovery and dedicated
emulator operations. Cash E2E remains NOT RUN pending approved Rider account access
and successful login, then current B09A preflight. No unrelated Trip, financial,
migration or Realtime publication changes were made. No push, PR or merge.


## Canonical Rider navigation correction (2026-11-13)

Isolated fix from main `7e2fcee6fa0ced1afe3a726fc32526b53c0ce7f9` adds
`/rider/cash-searching` and `/rider/canonical-trip` to the existing Rider-only
route policy. Unknown-route denial, session/role checks and runtime flags remain
intact. Production GoRouter tests exercise both mounted pages, query locators,
role/session replacement, sign-out and existing navigation. CI runs these tests
explicitly with Cash integration enabled; the default-OFF suite skips only those
two gated widget cases in addition to its four live skips. Astra High approved
with no blockers. Focused tests: 19 pass; scoped analysis and formatting clean.
Full serial suite: 2,784 pass, zero failures, six intentional skips (four live
and two gated router cases, which pass in the enabled focused/CI invocation). The owner authorized
PR/CI/merge and Rider-only APK replacement, then canonical recovery of the
original confirmed Cash Booking. No replacement Booking/Quote or blind Matching
replay is authorized.


## Rider read-only Trip recovery and first acceptance (2026-11-13)

A controlled test reconciled the old elapsed offer through the versioned backend
expiry RPC, then created one new real Cash Booking/Quote through Rider UI. Driver
accepted once before the 15-second deadline; canonical UNKNOWN recovery verified
the accepted Trip. Both authenticated participant reads and both device screens
observed the same accepted/version1 Trip. No completion, payment or settlement
command was invoked. Realtime/location continuity remains unverified: target
publication membership is missing and stale UI safely withholds location.

The isolated Rider recovery patch adds an explicit canonical status reread without
restarting the failed subscription, guards repeated taps, and displays verified
Trip identity. It preserves session/ownership/version/location validation and
introduces no writes or acceptance replay. Focused controller/widget/architecture:
40 pass. Full serial suite: 2,787 pass, zero failures, six intentional skips.
Scoped analysis, formatting and whitespace checks pass. Astra High APPROVE.
Actual device evidence remains in the approved protected external store, not Git.
