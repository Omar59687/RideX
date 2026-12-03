# P9-O01–O03 Rider Profiles & Help handoff

This is an offline, feature-local implementation. The production Rider profile
screen and application routes are unchanged. The default feature providers have
no authenticated session and return unavailable data.

The integration owner can mount `RiderProfileHelpScreen` under an existing
Rider-only route guard and override `riderWorkspaceSessionProvider` with the
authenticated Rider ID and `riderProfileHelpRepositoryProvider` with an
authorized adapter. Supply `onSignOut` from the existing session controller.
The controller immediately clears data when its session provider changes;
replacing the provider scope or disposing the route also invalidates old reads.

Repository operations: `readProfile(riderId)`, `editProfile(riderId, edit)`,
`readHelp(riderId)`, `readHelpDetail(riderId, requestId)`, and
`createHelp(riderId, draft)`. Every operation returns `RiderSuccess<T>` or
`RiderFailure<T>` with `unauthorized`, `expired`, or `unavailable`.
An adapter must verify the current Rider identity before and after awaits and
enforce exact ownership at the backend. Email is display-only; verification,
help request IDs, server statuses, pagination, profile write authorization and
server persistence await an approved backend contract. The fake supports seeded statuses, uses local IDs
and one in-memory list per Rider, without network or persistence. A completed
fake help request is never represented as delivered to a real support team.

No Card, payments, financial operations, or Supabase schema changes are involved.
