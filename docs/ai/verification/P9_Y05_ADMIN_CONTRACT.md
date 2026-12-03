# P9-Y05 Admin Backend Contract

## Scope and schema

This contract reuses `public.users`, `public.driver_profiles`, `public.trips`, and `public.payments`. It does not add states or tables. Driver application states remain `pending`, `approved`, and `rejected`. The Driver's canonical user ID is the application ID. Trip status and identity are read from `public.trips` without modifying its lifecycle.

Migration: `20261203160000_p9_y05_secure_admin_contracts.sql` (the local replay contains 51 migrations).

## Authorization

Every new Admin read and versioned decision verifies a valid, unexpired JWT session and confirms its `session_id` belongs to the same live `auth.sessions` user. The database then checks the current non-blocked `public.users.role = 'admin'`; client role metadata is not trusted. Missing, revoked, expired, blocked, demoted, or anonymous identities fail closed. New functions are `SECURITY DEFINER` with an empty `search_path`; execution is revoked from `PUBLIC`, `anon`, and `service_role`, and granted only to `authenticated` for guarded calls. No direct Driver approval or Payment write permission is added.

## Driver application operations

```sql
public.admin_list_driver_applications(
  requested_status text default 'pending',
  requested_limit integer default 20,
  cursor_created_at timestamptz default null,
  cursor_driver_id uuid default null
)
-- returns driver_user_id, display_name, email, approval_status,
-- rejection_reason, created_at, updated_at, version

public.admin_get_driver_application(target_driver_user_id uuid)
-- same row projection; missing application raises P0002

public.admin_decide_driver_application(
  target_driver_user_id uuid,
  expected_profile_version integer,
  requested_decision text, -- approve | reject
  requested_rejection_reason text default null
)
-- returns the persisted public.driver_profiles row
```

List status is one of the three stored states and page size is 1–50. Cursor pairs must be both null or both supplied. Ordering is `created_at DESC, user_id DESC`, with keyset pagination. Decisions lock the canonical user and profile rows and compare `expected_profile_version`; stale decisions raise SQLSTATE `40001`. The check and write occur under the same transaction, so concurrent approvals/rejections cannot silently overwrite a newer decision. Approvals clear an old rejection reason. Rejections require a trimmed 1–500 character reason, preserve the established nonterminal Trip guard, and reconcile availability offline. Both are audited using the existing Driver audit trigger/context.

The established `admin_approve_driver(uuid)` and `admin_reject_driver(uuid,text)` signatures remain available and delegate through a version snapshot to the versioned command. Existing lifecycle semantics, including re-review of an already approved/rejected Driver, remain intact. The new adapter uses the explicit versioned RPC. `admin_promote_user_to_driver(uuid)` is unchanged.

## Trip reads

```sql
public.admin_list_trips(
  requested_limit integer default 20,
  cursor_created_at timestamptz default null,
  cursor_trip_id uuid default null
)
public.admin_get_trip(target_trip_id uuid)
```

Both return only `trip_id`, `rider_id`, `driver_id`, canonical `status`, `created_at`, `updated_at`, `completed_at`, `terminated_at`, and `version`. List size is 1–100 and keyset ordering is `created_at DESC, id DESC`. Missing exact IDs raise `P0002`. Route coordinates, route labels, fare, payment/provider values, and profile details are not included. Existing participant RLS and Trip lifecycle policies are not changed.

## Cash visibility

```sql
public.admin_recent_cash_payments()
```

Returns at most 50 newest Cash rows with only `payment_id`, `trip_id`, `booking_request_id`, `final_amount_fils`, `currency`, `cash_status`, and `version`. The SQL filters `method = 'cash'`; Card rows cannot enter this projection. Card/provider identifiers, card status, brand, last four, raw payloads, and failure information are excluded. Canonical `cashSelected` remains a selected Cash method and does not imply collection, payment, or settlement. This contract has read-only intent and adds no financial mutation capability.

## Dart mapping

`SupabaseAdminAdapter` uses the active Supabase session, checks user and session identity both before and after every RPC, rejects stale async results after logout/account switch, and maps `40001` to `AdminFailure.stale`, validation SQLSTATEs to `validation`, `42501` to `unauthorized`, and auth/session failures to `expired`. Unknown/network and malformed responses fail as `unavailable`; Cash rows with any unexpected field are rejected. It returns persisted rows only.

Types and repository surface are in `lib/features/p9_backend/admin_contract.dart`:

- `listApplications` / `getApplication` / versioned `decideApplication`
- `listTrips` / `getTrip`
- `listCashPayments`
- `AdminPage<T>` and `AdminCursor`

No Moath P9-M01/M02/M03 published interfaces were present in the inspected tree. Integration mapping: Moath's driver application model maps by canonical `driverUserId`, status, reason, timestamps, and version; decision actions must pass the displayed version and handle `stale`; Trip list/detail use only the safe projection above; Cash UI consumes the seven Cash fields and must preserve canonical status semantics. Wire these repository calls behind Moath's existing abstractions without moving UI/fake repositories into the backend folder.

## Verification evidence

The isolated network-disabled Docker/PostgreSQL harness replays the complete 51-migration chain twice. The focused regression set reports 490 pgTAP assertions passed. P9-Y05 contributes 34 passing assertions covering Admin approve and reject, stale/invalid decisions, Rider/Driver/blocked/expired denial, bounded and cursor-paged Driver and Trip reads, exact Trip reads, sensitive-field omission, Cash-only filtering and status preservation, unchanged Trip versions, and audit events. The runner also tests concurrent decisions using two independent PostgreSQL sessions; one update commits and the stale loser receives `40001`, with one audit event.

The existing Admin/Driver tests 004, 005, 012, 014, 015, 016, 019, 027 and P9-Y01 through Y04 are included in `supabase/tests/ops/p9_y05_local_test.py`. The runner adapts test 016's dblink hostname to the isolated container Unix socket without changing its assertions. Existing RPC inventory assertion 11 in test 013 is a documented pre-existing baseline mismatch.

All 47 tests under `test/p9_backend` pass, including five focused Admin adapter tests. Focused Dart analysis reports no issues, and `git diff --check` passes. The focused Flutter adapter suite is `test/p9_backend/supabase_admin_adapter_test.dart`.
