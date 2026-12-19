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
5. **Google Maps & GPS integration verification**
   - Verify live Google Maps tiles, Places autocomplete billing/keys, reverse geocoding, and physical-device GPS permissions/accuracy across Rider Home, Plan Your Ride, Map Picker, and Saved Places Map Picker.
6. **Outstanding canonical Rider trip lifecycle & persistent rating verification**
   - Verify end-to-end live Supabase matching, driver arrival, active trip status transitions, trip completion, and persistent `rider_create_rating` submission on hosted Supabase.
7. **Background OS push notifications (deferred feature)**
   - Separate future feature (FCM / APNs token registration, server push dispatcher, notification click deep-linking). Explicitly distinct from foreground Supabase Realtime subscriptions.
