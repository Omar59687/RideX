# P9-O01–O03 Rider Profiles & Help handoff

This is a feature-local implementation. The existing application routes and
providers are unchanged. The default repository is unavailable and the fake
keeps requests in memory; it never represents local data as delivered to
support.

## Help request mapping for Yousuf

The production adapter should implement `RiderProfileHelpRepository` by
mapping its Help contract to these backend operations:

| Feature operation | Backend operation |
| --- | --- |
| `createHelp(riderId, draft)` | `HelpRequestRepository.submitRequest(riderId, HelpRequestDraft(...))` |
| `readHelp(riderId, limit, cursor)` | `listRequests(riderId, limit: limit, cursor: HelpRequestCursor(...))` |
| `readHelpDetail(riderId, requestId)` | `getRequest(riderId, requestId)` |

Map category and priority enum names directly. Map blank optional Trip/Payment
IDs to `null`; pass nonblank UUIDs unchanged. Preserve the controller's
`idempotencyKey` and the rest of the immutable payload on every retry. A
network timeout or unavailable result means **not confirmed**; keep the attempt
and ask the Rider to retry the same submission. Do not generate another key
until the logical submission has been confirmed. Preserve Yousuf's backend
ownership and validation checks: the Trip belongs to the requester, a Payment
belongs to the Rider and to the supplied Trip when both are present, and a
Driver cannot attach a Rider Payment. No Card or Stripe fields are included.

Map backend `open -> open`, `assigned -> inProgress`, and `resolved ->
resolved`. Map a returned parsed backend row to `RiderHelpDelivery.persisted`
only after the adapter confirms the authenticated user/session before and
after the call. Local fake rows remain `localOnly`.

The backend list uses 20 by default (accepted range 1–100) and an exclusive
keyset cursor `(created_at DESC, id DESC)`. Pass the last row's exact timestamp
and ID for Load More. A short page is the only end-of-list signal. If a later
page fails, retain earlier rows and allow retry. Clear rows, cursor and loading
state on logout/account change, and discard results that complete under a
different Rider session.

## Ownership and wiring

The integration owner can mount `RiderProfileHelpScreen` under an existing
Rider-only route guard, override `riderWorkspaceSessionProvider` with the
authenticated Rider ID and `riderProfileHelpRepositoryProvider` with the
feature adapter, and supply `onSignOut` from the existing session controller.
Yousuf owns concrete Supabase adapters, authenticated provider composition,
and routing; this branch does not change them.

Profile email remains display-only until a verified change flow exists. The
feature fake is deterministic and offline, uses local IDs, and has no durable
storage. Requests tagged `localOnly` show an explicit local-preview label;
only a production adapter may return `persisted`. No production route is
enabled by this feature branch.
