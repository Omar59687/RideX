# RideX Heritage Integration Backlog

Maintained on `feature/heritage-integration` to track deferred hosted-backend deployments, live-device integrations, and cross-role work that must NOT be fabricated or claimed before execution.

## Pending Hosted Deployment & Live Verification

1. **Saved Places migration execution & security verification**
   - Local migration prepared: `supabase/migrations/20261219120000_p9_y06_rider_saved_places.sql`
   - Verify RLS ownership, session binding (`private.rider_saved_place_session_is_active`), Home/Work unique indexes, concurrency-safe 12-place advisory lock, and coordinate constraints against live Postgres after authorized deployment.
2. **Cross-device Saved Places synchronization**
   - Client hybrid storage (`lib/features/rider_home/data/supabase_saved_places_storage.dart`) is wired and unit-tested; live cross-device sync activates automatically once `20261219120000_p9_y06_rider_saved_places.sql` is deployed.
3. **Notifications Realtime publication deployment**
   - Local migration prepared: `supabase/migrations/20261219120500_p9_y07_notifications_realtime_publication.sql` (`REPLICA IDENTITY FULL` + `supabase_realtime` publication for `public.notifications`).
4. **Live foreground notification delivery**
   - Client foreground Realtime subscription (`lib/features/p9_backend/supabase_notification_realtime.dart`) is wired and unit-tested; verify live `postgres_changes` delivery, reconnect recovery, and unread-badge synchronization against hosted Supabase once `20261219120500_p9_y07_notifications_realtime_publication.sql` is deployed.
5. **Google Maps, Places, routing, and GPS verification**
   - Verify live Google Maps tiles, Places autocomplete billing/keys, reverse geocoding, route geometry and estimates, and physical-device GPS permissions/accuracy across Rider Home, Plan Your Ride, Map Picker, and Saved Places Map Picker.
6. **Outstanding canonical Rider trip lifecycle & persistent rating verification**
   - Verify end-to-end live Supabase matching, driver arrival, active trip status transitions, trip completion, and persistent `rider_create_rating` submission on hosted Supabase.
7. **Background OS push notifications (deferred feature)**
   - Separate future feature (FCM / APNs token registration, server push dispatcher, notification click deep-linking). Explicitly distinct from foreground Supabase Realtime subscriptions.

## Batch 7 Local Verification and Deployment Dependencies

8. **Private Rider profile photos and completed-ride count**
   - Prepared migrations: `20261219121000_p9_y08_private_rider_avatars.sql` and `20261219121500_p9_y09_rider_completed_ride_count.sql`.
   - Replayed migrations in an isolated local Supabase stack. Verified owner-scoped uploads and signing, cross-account denial, activation and replacement, active-object deletion protection, removal, MIME and size controls, revoked-session denial, and a count of 25 completed rides beyond a history page.
   - The app decodes JPEG/PNG content, limits dimensions, and re-encodes a metadata-free JPEG. Storage independently checks size and declared MIME type. Storage does not decode the image bytes itself.
   - Deploy and verify these migrations only after authorization. Verify photo selection and signed URL renewal on physical Android/iOS devices. Verify hosted Account data after session restore. Objects that cannot be cleaned up because of a device crash, network loss, or session loss need a Storage API cleanup process that checks active profile references.
9. **Settings and support verification**
   - The Home notification badge preference persists per Rider on this device. The inbox continues to receive and display all authorized notifications. SMS, email, and background push delivery remain outside this setting.
   - The canonical trip-detail route passes its authorized trip ID into support. Local PostgreSQL verified trip linking and cross-Rider rejection. Local Auth and REST verified support request history after signing in again and duplicate submission prevention.
   - Hosted support and profile clients have yet to be verified against production data. See the existing Google Maps and GPS entry for physical-device verification.
10. **Rider-to-Driver applications**
   - Account and Settings explain that applications are unavailable. The same-account submission, document storage, rejection and resubmission, and Admin review and promotion remain in [the cross-role implementation plan](../proposals/P10_RIDER_TO_DRIVER_APPLICATION_PLAN.md).

## Batch 7 verification evidence

The local evidence is in the Windows Documents folder under
`RideX Evidence/Heritage Batch 7`. The archive `ridex-batch7-visual-evidence.zip`
contains 22 native captures at 1080×2400 and 420 dpi, 12 side-by-side comparisons,
and enlarged rendering crops. Light English and Dark Arabic use the original
archived final QA screenshots. Dark English and Light Arabic use fresh renders
of the exact approved prototype at `4badc883599cb092c8fce4782f16a975bceccf98`
because the archive contains no approved screenshots for those combinations.

The evidence folder also keeps the focused Flutter log with 80 passing tests,
the native capture log, and the closure analyzer and full Flutter logs.
`postgresql-closure.log` records all 24 passing local PostgreSQL assertions.
`local-api-closure.log` records successful local Storage checks for private
upload, signing, replacement and deletion, size and MIME controls, and
cross-account denial. The local Auth and REST checks also passed for profile
persistence after signing in again, email identity protection, session
revocation, support request deduplication, and account isolation.
Closure analysis reported 0 errors, 17 warnings, and 19 informational diagnostics.
The full Flutter run recorded 3,404 passes, 6 skips, and 6 failures. The
same six failures reproduced on the pre-Batch 7 commit `4ffc69e`. The
`pre-batch7-regression-baseline.log` and `pre-batch7-dark-mode-baseline.log`
files identify those failures.

## Rider Phase A & Targeted QA Corrections

See [Rider production routes](RIDER_PRODUCTION_ROUTE_MATRIX.md) for local
routing, repository, ownership, and feature-gate verification.

Completed locally on `feature/heritage-integration` (uncommitted, awaiting QA sign-off):
- Heritage visual parity integrated directly on canonical production routes (`/rider/confirmation`, `/rider/cash-searching`, `/rider/canonical-trip` arrival/active/completed, `/rider/rating/:tripId`, `/rider/canonical-payment`, `/rider/payment-status/:tripId`, `/rider/payment-method`) with Arabic RTL localization.
- Fixed Account capture fixture root cause (`profileRepositoryProvider` + `riderCompletedRideCountProvider`) and verified loading, error, retry, and populated states.
- Enforced driver location freshness (45s), trip/driver/rider ownership, hidden unverified driver markers on `HeritageTripMap` and `CanonicalRiderTripScreen`, and honest ETA distinction (never reusing booked passenger trip duration as live driver-to-pickup ETA).
- Fixed Saved Places offline deletion resurrection with durable account-scoped deletion tombstones (`PendingSavedPlaceDeletionsStorage`).
- Fixed Onboarding → Welcome flow, returning-user onboarding persistence, `/reset-password` recovery landing & `AuthChangeEvent.passwordRecovery` routing, and strict separation of Recent destinations from unrelated Saved Places.

Remaining hosted / live verification dependencies:
- Keep `RIDEX_ENABLE_CASH_MATCHING_INTEGRATION` off by default until hosted acceptance passes.
- Configure and verify hosted Supabase password recovery redirect URLs (`AuthChangeEvent.passwordRecovery` deep-link delivery).
- Deploy prepared migrations (`y06`–`y09`) and verify live Google Maps/Places/GPS, live driver-to-pickup ETA routing, foreground Realtime notifications, cross-device Saved Places sync, and private avatars only after explicit authorization.
