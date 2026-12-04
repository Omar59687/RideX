# P9-Y04 — Secure Help Request Contract

Migration: `20261203150000_p9_y04_secure_help_requests.sql`.

## Existing schema and persisted status

The implementation reuses `public.help_requests`, its existing unique
requester/idempotency index, foreign keys, checks, timestamps, version trigger,
and audit stream. The existing status enum remains `open`, `assigned`, and
`resolved`. Submission sets `open`; only the protected Admin functions change
status. Assignment and resolution update `version` and `updated_at`; resolution
also writes `resolved_at` and a bounded summary. Requester RPC projections
return status and version but omit internal assignment identity and resolution
summary. No new table or financial operation was added.

Authenticated clients retain RLS-filtered reads and have no direct INSERT,
UPDATE, DELETE, or TRUNCATE privileges. The owner/Admin policy additionally
requires a live, unexpired Auth session and a non-blocked account. Existing
service-role DML remains intact. The list and detail RPCs return only Help
Request fields and no Payment, Trip, or profile details.

## Submission

```text
public.user_create_help_request(
  requested_category_code text,
  requested_subject text,
  requested_message text,
  requested_priority public.help_request_priority default 'normal',
  target_trip_id uuid default null,
  target_payment_id uuid default null,
  requested_idempotency_key text default null
) returns public.help_requests
```

Only an authenticated, non-blocked Rider or Driver with a live GoTrue session
can submit. The requester ID comes from `auth.uid()`. The server assigns the
initial status and timestamps. Categories are `trip`, `payment`, `safety`,
`account`, and `other`; subject is 1–160 trimmed characters, message is 1–4000
trimmed characters, priority is the existing `low`, `normal`, `high`, or
`urgent` enum. Card-number and CVV-like content is rejected, preserving the
existing Cash-only graduation boundary.

An optional Trip must belong to the requester as Rider or Driver. An optional
Payment must belong to the requester as Rider; when a Trip is also supplied,
the Payment must reference that Trip. Drivers cannot attach Rider Payments.
Server-owned status, assignee, resolution, timestamps, version, and requester
identity are not accepted as client inputs.

The adapter requires a nonempty idempotency key from 1–128 trimmed characters.
The SQL function keeps its prior optional argument for compatibility with
existing callers. The existing unique index serializes concurrent inserts for
one requester/key. An identical normalized payload retry returns the original
persisted row without an extra audit event. Reusing the key with a different
category, subject, message, priority, Trip, or Payment returns SQLSTATE `PT409`
and message `help_request_idempotency_conflict`; it never changes the original
request and emits no additional audit event.

## List and detail reads

```text
public.user_list_help_requests(
  requested_limit integer default 20,
  cursor_created_at timestamptz default null,
  cursor_id uuid default null
) returns table (...safe Help Request projection...)

public.user_get_help_request(
  target_help_request_id uuid
) returns table (...safe Help Request projection...)
```

The projection contains request ID, requester ID, category, subject, message,
priority, optional Trip/Payment IDs, status, created/updated/resolved timestamps,
and optimistic version. It omits `assigned_admin_id` and
`resolution_summary`. Page bounds are 1–100; cursor fields must be both null or
both present. Order and continuation use `(created_at DESC, id DESC)` and an
exclusive pair cursor. Riders and Drivers see only their requests. Active
Admins retain authorized all-request reads for P9-Y05. A foreign or missing
exact ID produces the same unauthorized result.

## Admin status workflow

```text
public.admin_assign_help_request(
  target_help_request_id uuid, expected_version integer, target_admin_id uuid
) returns public.help_requests

public.admin_resolve_help_request(
  target_help_request_id uuid, expected_version integer,
  requested_resolution_summary text
) returns public.help_requests
```

Both require a live non-blocked Admin session. Assignment requires an `open`
request and a non-blocked Admin assignee. Resolution requires `assigned`, a
matching expected version, a 1–1000 character summary, and rejects payment-card
data. Stale versions retain SQLSTATE `40001`; existing `help_request.assigned`
and `help_request.resolved` audit events remain. Requesters cannot mutate
status or Admin fields directly.

## Dart integration

`HelpRequestRepository`, `HelpRequestDraft`, `BackendHelpRequest`, paging, and
typed errors are in `lib/features/p9_backend/help_request_contract.dart`.
`SupabaseHelpRequestAdapter` calls the three user RPCs and reads the current
authenticated session. It verifies user and JWT session ID before and after
each await, discards stale account results, returns only parsed persisted
rows, and never fabricates a successful write after transport uncertainty.

| Dart operation | Supabase operation |
| --- | --- |
| `submitRequest(userId, draft)` | `user_create_help_request` |
| `listRequests(userId, limit, cursor)` | `user_list_help_requests` |
| `getRequest(userId, requestId)` | `user_get_help_request` |

`HelpRequestFailure` mapping: `validation` for local/database validation,
`duplicate` for `PT409`, `unauthorized` for `42501`, `expired` for missing,
expired, revoked, or switched sessions, and `unavailable` for network,
unexpected database, or malformed responses. An uncertain submission response
is never retried automatically; retry the same user action with the same key.

## Omar P9-O02 integration handoff

Omar's published `RiderProfileHelpRepository` provides `createHelp(riderId,
RiderHelpDraft(subject, message))`, `readHelp(riderId)`, and
`readHelpDetail(riderId, requestId)`. The displayed request model contains
subject, message, ID, owner, and status; `inProgress` maps to backend `assigned`.
It currently has no category, priority, Trip/Payment references, idempotency
key, or list cursor. Do not silently generate a fresh key per retry: that
would permit a duplicate after an uncertain network response. Before wiring
the real adapter into Omar's provider, extend the feature-local contract/UI to
retain and reuse a key for each submission, expose category/priority as
approved, and add cursor-aware list loading. A compatibility view can map
`open -> open`, `assigned -> inProgress`, and `resolved -> resolved`. Omar's
UI, interface, controller, fake, and provider are unchanged in this task.

## Verification

The isolated, network-disabled Docker/PostgreSQL runner replayed the full
chain twice: **50 migrations applied on each replay**. Across the selected
database suites, **308 assertions passed** and one known baseline assertion
failed: the existing `013_phase3_rls_rpc_hardening.test.sql` hard-coded RPC
inventory does not include authorized functions already present in the Phase 9
backend. P9-Y04's own pgTAP suite passed **51/51**; P9-Y01 (26), P9-Y02 (30),
P9-Y03 (45), role authorization (29), Help foundation (68), and Cash exposure
(15) suites passed. No new database regression failed.

Independent-session concurrency checks passed for notification read state,
rating submission, and Help Request submission. The Help Request race used two
PostgreSQL connections and verified one row, one creation audit, and a typed
conflict when concurrent requests reused a key with different payloads.

The focused Flutter command passed **52 tests** across the new adapter,
existing P9 backend adapters, and Omar's `test/p9_rider` suite. An additional
**115 Auth, session, role-authorization, and Rider Trip regression tests** also
passed. Focused Dart analysis of `lib/features/p9_backend` and
`test/p9_backend` found no issues; `dart format` and `git diff --check` passed.
Full `flutter analyze` reported
34 existing issues elsewhere, including three undefined
`DriverHandoffReadState` references in `test/driver_completion_status_screen_test.dart`.

Focused Flutter coverage includes successful persistence mapping, invalid
input, duplicate/unauthorized/network errors, empty and paged results, exact
detail and persisted status, expiry, account switching, and stale asynchronous
results.
