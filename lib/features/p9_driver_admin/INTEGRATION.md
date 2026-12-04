# P9-M01–M03 follow-up — Moath frontend alignment to Yousuf P9-Y05

**Scope:** Driver/Admin contract, widgets, deterministic preview fakes,
persisted-mode presentation contract and tests. Yousuf owns the Supabase
adapter, session/role and route/provider composition, and database changes.
The UI defaults to Preview Mode. The authenticated composition must override
`driverAdminModeProvider` to Persisted Mode together with the authorized
repository/session providers. A fake repository is always presented as Preview
Mode, even if a mode override is accidentally supplied.

Approve/Reject success text is emitted only after a successful repository
decision result. In Persisted Mode this relies on the Y06C bridge, which returns
success only after the authorized versioned backend decision and session
revalidation succeed. Stale, unauthorized, expired and other failures stay on
the typed failure path; a fake's local response is never described as saved.

## Exact Backend matching reference

Read these documents from Yousuf's `feature/p9-yousuf-backend` branch:

- `docs/ai/verification/P9_Y05_ADMIN_CONTRACT.md`
- `lib/features/p9_backend/admin_contract.dart`
- `lib/features/p9_backend/supabase_admin_adapter.dart`

This Moath frontend no longer sends numeric offsets, non-versioned decisions,
or assumes a Cash amount belongs to a Trip.

### Admin Driver applications

- `DriverAdminRepository.readApplications(adminId, status, limit, cursor)`
  maps to `AdminBackend.listApplications(adminId, status: status.name,
  limit: limit, cursor: AdminCursor(cursor.createdAt, cursor.id))`.
- Current frontend page size is 10. Backend accepts 1..50. Status is
  **one of pending/approved/rejected**, not an invented all-status request.
- UI filter tracks a single backend status and displays the loaded page
  count only (not a claimed database total).
- `DriverApplicationView` carries canonical Driver ID via `driver.id`,
  display name/email/role/status, rejectionReason, createdAt (UTC),
  updatedAt (UTC), and version (positive integer).
- `DriverAdminCursor` is the keyset pair (created_at, driver_user_id),
  sorted `created_at DESC, driver_user_id DESC`. No offsets or local
  continuation snapshots should be used by production adapters.
- `reviewApplication(adminId, driverId, expectedVersion, decision,
  rejectionReason)` maps to `AdminBackend.decideApplication(adminId,
  driverId, expectedVersion, 'approve'|'reject',
  rejectionReason: reason)`. Reject demands 1..500 trimmed characters;
  approve sends null and clears the prior reason.
- `40001` -> `DriverAdminFailure.stale`; surface a Refresh action.
  `validation`, `unauthorized`, `expired` and `unavailable`
  are typed and cannot leak RPC error messages.
- Offline fake increments version deterministically and rejects stale
  versions. **No in-memory decision is a persisted approval.**
- Backend re-review of approved/rejected Drivers is supported; do not
  invent a pending-only state-machine restriction. Server still enforces
  nonterminal Trip/approval safety constraints.

### Trips

- `DriverAdminTripView` fields align with `AdminTripRecord`: Trip ID,
  Rider/Driver IDs, canonical lifecycle status, UTC created/updated,
  optional completed/terminated timestamps, and version.
- **Admin** list/detail maps to `AdminBackend.listTrips/getTrip`
  with `AdminCursor(created_at, trip_id)` for 1..100 limit and bounded
  nextCursor. There are no pickup/destination labels, coordinates, fare,
  or Cash fields on this endpoint; UI must not invent them.
- **Driver** list/detail must instead map through the existing authorized
  Driver history reader (`DriverTripHistoryReader`) or a separately
  authorized adapter: Y05's Admin RPCs are Admin-only. Driver history
  lacks Rider ID, completed/terminated timestamps; these must remain
  unavailable/nullable, never fabricated. Both pagination ordering and
  status must be reconciled against the chosen Driver reader.
- Reject cross-driver identity and stale sessions both before and after
  awaits. The fake is scoped by driver ID; actual enforcement remains in
  Yousuf's guarded adapter/database.

### Admin Cash visibility

- Cash **never** comes from `AdminTripRecord` or Trip completion status.
- New `readCashPayments(adminId)` is Admin-only and maps to Y05
  `AdminBackend.listCashPayments(adminId)` / the
  `admin_recent_cash_payments` RPC.
- Backend projection is only paymentId, optional tripId,
  bookingRequestId, finalAmountFils, currency, cashStatus, version;
  no Card rows or provider metadata.
- Adapter maps *authorized persisted data* to
  `DriverAdminCashView`, which constructs typed canonical
  `CashPayment`. The UI uses only
  `AdminSanitizedPayment.fromCash(cash.payment)` via
  `AdminSanitizedPaymentCard`. IDs/provider values are not displayed.
- Missing Cash data is **Unavailable**, not 0 JOD. `cashSelected`
  is `Selected (unpaid)`, not `Paid`.
- No payment mutation, cash collection or settlement is allowed here.

## Integration/authorization rules

- Entry point: `DriverAdminWorkspaceScreen`.
- Default session: null. Default repository: unavailable (fail closed).
- Supply `driverAdminSessionProvider` and
  `driverAdminRepositoryProvider` overrides together from the guarded
  authenticated scope. Invalidate/recreate on account/role/expiry change.
- Do not trust a UI actor ID as proof of Admin/Driver authorization.
  Check trusted auth ID, JWT session ID, role/block state and authorized
  database output before and after each async call.
- No shared routing/providers were changed on Moath's branch.
- No Supabase/Stripe/Card/provider execution or hosted deployment.

## Offline testing and delivery

From a Flutter 3.41.2 environment:

```powershell
flutter pub get
flutter test test/p9_driver_admin
dart analyze lib/features/p9_driver_admin test/p9_driver_admin
dart format --output=none --set-exit-if-changed lib/features/p9_driver_admin test/p9_driver_admin
git diff --check
```

Record actual outcomes in the follow-up PR. Tests and analysis must be
**executed**, not assumed from previously passing P9-M01–M03 results.
Restore unrelated generated platform files and pubspec.lock after testing
only when changed solely by dependency resolution. Do not merge to main
until reviewed; Yousuf activates routes/providers after reconciliation.
