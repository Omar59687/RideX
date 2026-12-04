# P9-Y01 — Rider Profile Read and Update Contract

## Database authorization

Migration `20261203120000_p9_y01_profile_authorization.sql` is additive. It
reasserts self-row SELECT policies for `users`, `rider_profiles`, and
`driver_profiles`, and replaces `users_update_own_safe_fields` with a policy
that requires `auth.uid() = users.id` and `is_blocked = false` both before and
after the update. The existing table grants remain in force: authenticated
clients may update only `users.display_name` and `users.photo_url`.

`users` self-read remains available to blocked users because the current
`ProfileService.fetchAppUser` needs the row's `is_blocked` value to construct
`SessionState.blocked` during session restoration. This does not grant access
to another user's row. The P9 feature adapter rejects blocked users for profile
read/edit operations, and database RLS denies blocked-account mutations.

No `role`, `email`, `id`, or `is_blocked` update is permitted to authenticated
clients. Driver approval, rejection reason, availability, and role transitions
remain owned by the existing guarded Admin RPCs and policies; the new policy
does not alter SECURITY DEFINER Admin execution.

## Field contract and validation

| Operation | Field | Contract |
| --- | --- | --- |
| Read | `id` | UUID; must equal the current non-expired Supabase Auth user. |
| Read | `role` | Existing database role; Rider adapter requires `rider`. |
| Read | `display_name` | Required; trimmed length 1–100 by `users_display_name_bounded`. |
| Read | `email` | Required; existing normalized email constraint, 3–320 characters. |
| Read | `photo_url` | Nullable; when set, HTTPS and at most 2048 characters. |
| Read | `is_blocked` | Required boolean; true is rejected by the feature adapter. Auth restoration still reads it to block the session. |
| Update | `display_name` | The existing `RiderProfileEdit.name`; the feature validator requires 2–80 characters and rejects control characters. Backend schema accepts 1–100 characters. |
| Update | `photo_url` | Existing database writable column (HTTPS, at most 2048 characters); not exposed by Omar's current `RiderProfileEdit` contract. |

The adapter never accepts identity or privilege fields in its update input. It
updates only `display_name`, filters by the authenticated owner ID, returns the
updated row, then rechecks session identity after the await. RLS is the server
authority; client checks provide early failure and stale-session protection.

## Adapter operations and errors

`SupabaseRiderProfileAdapter.readProfile(riderId)` selects
`id,role,display_name,email,photo_url,is_blocked` from `public.users` where
`id = riderId`. `editProfile(riderId, edit)` updates `display_name` only and
returns the same permitted profile fields. Both methods match the existing
`RiderProfileHelpRepository` profile method signatures and return
`RiderSuccess<AppUser>` or `RiderFailure`.

| Failure | Mapping |
| --- | --- |
| Missing, expired, or changed Auth session | `RiderFeatureFailure.expired` |
| Foreign identity, missing row, blocked account, or non-Rider role | `RiderFeatureFailure.unauthorized` |
| Database constraint/input failure, malformed row, or transport failure | `RiderFeatureFailure.unavailable` |

Raw PostgREST/Auth messages are never returned through the feature contract.
Database direct update violations use SQLSTATE `42501` (grant/policy/trigger);
schema checks use `23514`. A blocked owner update is filtered by RLS and affects
zero rows; the adapter maps the absent returned row to `unauthorized`.

## Frontend integration mapping

Omar's `RiderProfileHelpRepository.readProfile` and `editProfile` operations
are implemented in Yousuf's `lib/features/p9_backend/` namespace without
changing the interface, fake, or UI. Final integration can compose these
profile operations with the separately implemented help-request methods. The
current contract edits only the name; photo editing requires a reviewed
frontend-owned interface extension before the existing `photo_url` grant is
used by the app. Current Rider and Driver profile presentations and auth
session restoration are unchanged.

## Verification

`supabase/tests/database/20261203120000_p9_y01_profile_authorization.test.sql`
covers owner and cross-user table access, allowed writes, protected-column
denials, blocked writes, database input checks, writable-column grants, and the
existing Admin promotion RPC. Dart contract tests pin the frontend name
validation used by the adapter.
