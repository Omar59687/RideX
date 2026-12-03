# P9-Y03 — Persistent Trip Rating Contract

Migration: `20261203140500_p9_y03_secure_ratings.sql`.

## Existing schema and immutable submission

The existing `public.ratings` table remains the persisted record:

| Field | Meaning |
| --- | --- |
| `id` | Server-generated UUID |
| `trip_id` | Canonical Trip UUID; existing unique constraint permits one Rating per Trip |
| `rater_user_id` | Derived from the authenticated Rider session |
| `ratee_user_id` | Derived from the Trip's canonical `driver_id` |
| `score` | Smallint from 1 through 5 |
| `comment` | Optional; at most 1000 trimmed characters |
| `feedback_tags` | JSON array; at most 10 lowercase tags, each 1–32 characters matching `[a-z0-9][a-z0-9_-]*` |
| `created_at` | Database timestamp |

The migration preserves the existing `trip_id` unique constraint, indexes,
ratings, Driver aggregate triggers, and Admin visibility. It does not add a
rating edit or delete operation. Authenticated users retain RLS-filtered SELECT
only; INSERT, UPDATE, and DELETE remain revoked. Ratings are written only by
the guarded SECURITY DEFINER submission RPC.

## Session and submission authorization

`private.rating_session_is_active()` requires `auth.uid()`, an unblocked
account, a future JWT `exp`, and a matching `session_id` row in
`auth.sessions` for that user whose `not_after` is null or in the future.
Missing claims, an expired JWT, revoked/missing session, blocked account, or
missing GoTrue session relation fails closed. The submission RPC additionally
requires the current database role to be `rider`.

The canonical Trip row is selected `FOR UPDATE`. Its authoritative status must
be `completed`, and `rider_id` must equal the session user. The RPC derives the
Rater and Driver from that authenticated identity and locked Trip; it accepts no
client-supplied ownership IDs. Missing, foreign, pending, cancelled, or other
non-completed Trips return SQLSTATE `42501` with the same authorization
message.

### Submission RPC

```text
public.rider_create_rating(
  target_trip_id uuid,
  requested_score smallint,
  requested_comment text default null,
  requested_feedback_tags jsonb default '[]'::jsonb
) returns public.ratings
```

The first valid submission inserts and audits one Rating. A later submission
for that Trip raises SQLSTATE `PT409` with message `rating_duplicate` (HTTP
409), whether the retry is identical or contains a different score/comment.
The prior row is never returned as a successful retry and never modified. The
unique `trip_id` constraint remains the final guard; a concurrent uniqueness
race on that constraint is translated to the same `PT409` result. The audit
event is written only after a successful insert, so a duplicate cannot add an
audit event or refresh aggregate counts.

Other database errors:

| SQLSTATE | Meaning |
| --- | --- |
| `42501` | Missing/expired/revoked/blocked/unauthorized session, wrong role, or Trip not owned/completed |
| `22023` | Invalid score, comment, tags, page limit, or cursor |
| `PT409` | Existing Rating for the Trip; stable duplicate conflict |
| `23505` | A uniqueness conflict outside the canonical Trip duplicate is not hidden |

## History reads

The `ratings_safe_select` RLS policy now also requires an active session. It
keeps participant isolation and existing Admin moderation visibility:
Riders can read rows where they are the Rater, Drivers can read rows where they
are the Ratee, and a nonblocked Admin with a live session retains moderation
read visibility.

All RPC history reads use the same active-session check and return only Rating
rows; they do not embed Trip, Payment, or profile records.

| RPC | Signature | Contract |
| --- | --- | --- |
| History list | `user_list_ratings(requested_scope text default 'submitted', requested_limit integer default 20, cursor_created_at timestamptz default null, cursor_id uuid default null) returns setof public.ratings` | Rider `submitted` or Driver `received` history only. Limit is 1–100. Cursor values are both null or both set. Stable order is `(created_at DESC, id DESC)`; the pair is an exclusive continuation cursor. No rows is an empty history. |
| Exact detail | `user_get_rating(target_rating_id uuid) returns public.ratings` | Rider Rater, Driver Ratee, or active Admin only. Missing and foreign IDs return the same `42501` response. |

Wrong role/scope, foreign detail, and missing IDs fail closed with `42501`.
Invalid page bounds or partial cursors fail with `22023`.

## Dart adapter

`RatingRepository` and `SupabaseRatingAdapter` live under
`lib/features/p9_backend/`:

| Adapter method | Supabase operation |
| --- | --- |
| `submitRating(riderId, draft)` | `rpc('rider_create_rating', {'target_trip_id', 'requested_score', 'requested_comment', 'requested_feedback_tags'})` |
| `listHistory(userId, scope, limit, cursor)` | `rpc('user_list_ratings', {'requested_scope', 'requested_limit', 'cursor_created_at', 'cursor_id'})` |
| `getRating(userId, ratingId)` | `rpc('user_get_rating', {'target_rating_id'})` |

The adapter validates the local session and requested user before each call,
captures the JWT session ID, then checks the user and same session ID again
before returning any result. It never supplies a Rater or Ratee ID. It returns
database rows and does not synthesize a Rating after a network failure or
uncertain response.

| `RatingFailure` | Mapping |
| --- | --- |
| `validation` | Local invalid draft/page or database `22023`/`22P02` |
| `duplicate` | Database `PT409` (`rating_duplicate`) |
| `unauthorized` | Database `42501`, including role/ownership/scope rejection |
| `expired` | Missing, locally expired, switched session, or Auth/JWT error |
| `unavailable` | Transport, unexpected database, or response decoding failure |

An uncertain network response maps to `unavailable`; the adapter does not
retry. If the first request committed, a user-initiated retry receives the
database's `PT409` duplicate response.

## Sanad P9-S03 handoff

`lib/features/p9_engagement/` and `test/p9_engagement/` are not present on this
branch, so no Sanad interface, fake, screen, or provider was changed. At final
integration:

1. On the Rider rating screen, construct `RatingDraft(tripId, score, comment,
   feedbackTags)` from the canonical completed Trip ID and selected form state.
2. Call `submitRating(currentUserId, draft)` once per user action. Use the
   returned `BackendRating` to confirm persisted state.
3. Map `duplicate` to the existing “already submitted”/repeat-submission UI;
   map `unauthorized` and `expired` to their explicit contract outcomes;
   map `validation` to form errors; map `unavailable` to retryable failure.
   Do not display a success state after timeout/network uncertainty.
4. Map Rider rating history to `listHistory(userId,
   RatingHistoryScope.submitted)` and Driver received history to
   `RatingHistoryScope.received`; pass each page's `nextCursor` for continuation.
5. Use `getRating(userId, id)` for an authorized detail route if Sanad's
   reviewed interface needs one. Keep result/pagination state in Sanad's
   controller and preserve his fake for offline UI tests.

The existing `RatingScreen` still says the rating is session-local and submits
demo state. It remains untouched pending final contract/provider integration.

## Verification

The isolated local Docker/PostgreSQL harness replayed the complete migration
chain twice: 49 migrations applied on each replay, including this additive
migration. The P9-Y03 pgTAP file passed all 45 assertions. The focused
P9-Y01/P9-Y02 and role/rating suites contributed 153 passing assertions; the
focused total was 198 passes. One assertion in
`013_phase3_rls_rpc_hardening.test.sql` remains a known baseline failure: its
hard-coded backend RPC inventory omits an already-present authorized RPC. No
new migration, P9-Y03, or session-isolation failures occurred.

Two independent PostgreSQL sessions raced submissions with different scores
for the same completed Trip. Exactly one row and one `rating.created` audit
record persisted; the loser received the `PT409` duplicate result. The
single-session pgTAP suite also verified duplicate stability and no duplicate
audit event.

Focused Flutter tests passed: 40 tests across the rating, notification,
profile adapters, and Rider Trip lifecycle. `dart format` reported no pending
format changes, `dart analyze lib/features/p9_backend test/p9_backend` found no
issues, and `git diff --check` is run before commit. Full `flutter analyze`
reports 34 pre-existing issues elsewhere in the project, including three
compile errors in `test/driver_completion_status_screen_test.dart` for the
unavailable `DriverHandoffReadState`; no issue points to the P9-Y03 files.

The Sanad P9-S03 interface is not published in this checkout. The contract
above is ready for his UI/provider integration; current screen wiring remains
an explicit integration dependency and was left unchanged.
