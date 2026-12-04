# P9-Y02 — Persistent Notification Contract

Migration: `20261203130000_p9_y02_notification_contracts.sql`.

## Stored row

The existing `public.notifications` table remains the source of truth. Its
client-visible fields are `id`, `recipient_user_id`, `type_code`, `title`,
`body`, `safe_payload`, `created_at`, `read_at`, and `expires_at`. The backend
creation-only fields `deduplication_key` and recipient assignment remain
server-owned. Payload size and sensitive-key restrictions are enforced by the
existing checks and reference-authorization trigger.

## Authorization and session rules

`private.notification_session_is_active()` verifies `auth.uid()`, a nonblocked
Rider, Driver, or Admin account, an unexpired JWT `exp`, and a matching
`auth.sessions.id` / `user_id` whose `not_after` has not passed. Missing session
claims, a missing GoTrue session table, revoked sessions, expired tokens,
blocked users, and missing/unknown users fail closed. A present but invalid
session does not fall back to user identity alone.

The existing `notifications_recipient_or_admin_select` policy keeps its Admin
moderation visibility, now requiring a valid session and hiding expired rows.
Rider and Driver direct reads are restricted to their own active rows. Ordinary
clients retain SELECT only; INSERT, UPDATE, and DELETE remain revoked. Trusted
creation continues through
`backend_create_notification(uuid,text,text,text,jsonb,timestamptz,text)`,
which remains executable by `service_role` only. No client creation contract
was added.

## RPCs

All user RPCs require an active database-verified session and are executable by
`authenticated` only. SQLSTATE `42501` is the authorization failure; `22023`
rejects invalid bounds/cursors.

| RPC | Signature / result | Behavior |
| --- | --- | --- |
| List | `user_list_notifications(integer, timestamptz, uuid) returns setof public.notifications` | Recipient-only active rows; `requested_limit` is 1–100 (default 20). Cursor timestamp and ID must both be null or both provided. Ordering is `created_at DESC, id DESC`; next page uses the last row's pair as an exclusive cursor. |
| Exact read | `user_get_notification(uuid) returns public.notifications` | Returns an active notification only for its recipient; foreign, missing, and expired IDs all return the same `42501` message. |
| Unread count | `user_unread_notification_count() returns bigint` | Exact recipient count among active, unread rows. |
| Mark one | `user_mark_notification_read(uuid) returns public.notifications` | Recipient-only, active row. `read_at` is set once by the database; repeated and concurrent calls preserve the first timestamp. |
| Mark all | `user_mark_all_notifications_read() returns bigint` | Sets `read_at` only for the caller's active unread rows and returns the affected count. Repeated calls return zero after the first successful operation. |

An expired notification is absent from direct SELECT, list, exact read, unread
count, and read mutations. Database timestamp comparison uses server time.

## Dart adapter

`NotificationRepository` and `SupabaseNotificationAdapter` are under
`lib/features/p9_backend/`. The adapter exposes `listNotifications(userId,
limit, cursor)`, `getNotification(userId, id)`, `unreadCount(userId)`,
`markRead(userId, id)`, and `markAllRead(userId)`. Notification results retain
the safe payload, type code, timestamps, and durable `readAt`; `isRead` derives
from `readAt`. `NotificationPage.nextCursor` is provided only for a full page.

The adapter captures user and JWT session ID before every operation and checks
the same live session after awaiting it. A user switch, local expiry, or stale
response fails as `NotificationFailure.expired`; SQLSTATE `42501` maps to
`unauthorized`; transport, decoding, and constraint errors map to `unavailable`.
Raw backend error text is not exposed. Server-side session validation remains
authoritative when a session was revoked remotely but the client token has not
yet refreshed.

## Sanad integration mapping

`lib/features/p9_engagement/` and `test/p9_engagement/` are not present in this
checkout, so this change does not alter Sanad's interface, fake, UI, or shared
provider composition. At final integration, map the operations as follows:

| Sanad behavior | Adapter call |
| --- | --- |
| Rider/Driver initial list and retry | `listNotifications(userId)` |
| Load next page | `listNotifications(userId, cursor: previous.nextCursor)` |
| Detail by existing notification ID | `getNotification(userId, id)` |
| Header unread badge | `unreadCount(userId)` |
| Tap one unread item | `markRead(userId, id)`, then update the controller with returned row |
| Mark all read | `markAllRead(userId)`, then refresh count/list from server |

Translate `expired`, `unauthorized`, and `unavailable` into Sanad's explicit
Expired, Unauthorized, and Failure results. Keep retry and pagination state in
Sanad's controller. Do not treat the existing session-local `AppNotification`
provider as persisted storage; replace it only during reviewed final provider
composition. Database-side row ownership remains authoritative even when a
client passes another user's ID.

## Verification

Database assertions are in
`supabase/tests/database/20261203140000_p9_y02_notification_contracts.test.sql`.
They exercise Rider and Driver isolation, direct table reads and denied writes,
cursor pagination and bounds, exact reads, unread counts, durable and
idempotent single/bulk reads, expired JWTs/notifications, blocked and revoked
sessions, and backend-only creation. Existing notification foundation tests
also run with explicit disposable GoTrue session fixtures.
