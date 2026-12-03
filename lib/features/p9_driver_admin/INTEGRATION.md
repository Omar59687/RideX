# P9-M01–M03 — Moath Driver & Admin UI handoff

Branch: `feature/p9-moath-driver-admin`. This directory is **an offline-only
feature foundation**, not an activated driver/admin application route.

## Entry point

- `DriverAdminWorkspaceScreen` in `driver_admin_screen.dart`
- `driverAdminControllerProvider` in `driver_admin_controller.dart`
- Override `driverAdminSessionProvider` with the *currently authenticated*
  actor ID and `driverAdminRepositoryProvider` with Yousuf's authorized adapter.
- The default provider intentionally has no session and no network adapter.
- When auth identity or role changes, dispose/recreate the feature's provider
  scope or call `switchSession(null)`; never keep previous user's cache.

## Abstract adapter contract

`DriverAdminRepository` in `driver_admin_contract.dart`:

1. `readActor(actorId)` — authorized authenticated Driver/Admin identity.
2. `readDriverProfile(driverId)` — Driver name, approval, and optional vehicle
   fields; no synthetic rating or plate. Driver-only.
3. `readApplications(adminId, offset, limit)` — Admin-only bounded list,
   deterministic paging. `limit` is 1..20 in the fake.
4. `reviewApplication(adminId, driverId, decision)` — active Admin-only
   approve/reject of pending applications. May return conflict/unauthorized/
   expired/unavailable. **This must be wired to trusted server decisions**, not
   direct writes; never trust the UI's role or a caller-supplied actor ID.
5. `readTrips(actorId, offset, limit)` — authorized Driver-owned or Admin-safe
   Trip list. Status is `DriverTripLifecycleStatus`.
6. `readTrip(actorId, tripId)` — authorized exact Trip detail. Include Cash
   only if backed by a canonical authorized `CashPayment`; otherwise `null`.

Results: `DriverAdminSuccess<T>` or `DriverAdminDenied<T>` with typed
`DriverAdminFailure` (unauthorized, expired, unavailable, conflict, notFound).
No raw backend messages should enter UI text.

## Unresolved backend mapping questions for Yousuf

- Exact approved Admin driver-application list and decision RPC, its arguments,
  state/version preconditions, and audit/idempotency requirements.
- Which vehicle fields are authorized for Driver profile; where optional fields
  are read from and whether a driver pending approval can read them.
- Admin-safe Trip pagination/visibility, ordered cursor versus offset mapping,
  status/route fields, and authorized Cash summary/amount presence.
- On session expiration, hook app sign-out/redirect in shared route guards.

Never display fake status, local review decisions, or Cash values as persisted.
`AdminSanitizedPayment.fromCash` is reused only for a typed Cash object;
payment, provider and idempotency identifiers are not displayed. Cash selected
means unpaid. **No Cash transitions, payment writes, Card, Stripe, or production
deployment.**

## Offline acceptance

Run from repo root with Flutter SDK:

```bash
flutter pub get
flutter test test/p9_driver_admin
dart analyze lib/features/p9_driver_admin test/p9_driver_admin
```

Run the complete non-live suite after integration and document any existing
baseline failures. The production route and Supabase wiring belong to Yousuf
and must not be added on this branch.
