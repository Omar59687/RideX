# Rider production-route integration matrix

Phase A baseline is commit `0232ab696e2f8a8d4e939b675dd027214c81cd38`
on `feature/heritage-integration`. The approved Heritage prototype is
`4badc883599cb092c8fce4782f16a975bceccf98`. This audit covers local source,
routing and fixtures. Hosted service behavior requires separate verification.

Route declarations are in [app_router.dart](../../../lib/app/router/app_router.dart)
and policy is in [route_guards.dart](../../../lib/app/router/route_guards.dart).
Loading retains public forms and sends protected routes to Splash. Signed-out
sessions go to Sign in. Missing profiles, blocked users and pending or rejected
Drivers go to their designated routes. Rider-only routes require the Rider
role. History, Settings and Notifications are shared entries with role-specific
composition. UUIDs and deep links are locators. Repositories recheck the session
and the backend applies participant, actor or owner authorization.

## Entry, planning and fare

| Production route and screen | Heritage presentation | State, owner and authoritative contract | Preconditions and legacy dependencies | Local coverage |
| --- | --- | --- | --- | --- |
| `/` — SplashScreen | Heritage entry | SessionController restores cached Supabase session via SupabaseAuthRepository and reads the matching users/profile rows | Configured URL and publishable key validated at bootstrap. Offline builds use MockAuthRepository | auth_domain_session_test, auth_v2_test, session_route_guards_test |
| `/onboarding`, `/welcome` — OnboardingScreen, WelcomeScreen | Heritage entry flow | Local entry UI and `ridex_onboarding_completed_v1` persistence; finishing or skipping Onboarding routes to `/welcome`, and returning unauthenticated users skip directly to `/welcome` | Public and redirected after authentication | onboarding_navigation_test, heritage_phase1_auth_theme_l10n_test, rider_v2_adaptive_accessibility_test |
| `/sign-in`, `/sign-up` — SignInScreen, SignUpScreen | Heritage forms | SessionController, SupabaseAuthRepository and AuthService; GoTrue password auth and Rider signup bootstrap, then profile and role restoration | Unconfigured demo builds alone offer demo sign-in or phone entry. Live signup uses server-side role policy | auth_v2_test, auth_domain_session_test, role_authorization_migration_test, live_supabase_auth_test opt-in |
| `/forgot-password`, `/reset-password`, `/verify-otp` — ForgotPasswordScreen, ResetPasswordScreen, VerifyOtpScreen | Heritage recovery, set-new-password, and demo OTP | PasswordRecoveryRepository calls GoTrue `resetPasswordForEmail`; `appRouterProvider` routes `AuthChangeEvent.passwordRecovery` callbacks to `/reset-password`, which calls `auth.updateUser` only with an active recovery session (fails honestly if missing/expired) | Configured OTP is unavailable. Hosted Supabase redirect URL configuration and email delivery still need live verification | auth_v2_test, auth_domain_session_test, heritage_targeted_qa_corrections_test |
| `/profile-error`, `/account-blocked` — ProfileErrorScreen, AccountBlockedScreen | Shared session error surfaces | SessionController and AuthRepository; retry restore or sign out | Guards prevent protected navigation in both states | session_route_guards_test, auth_domain_session_test |
| `/rider/home` — RiderHomeScreen | Everyday Option A, native map sheet and Heritage fallback artwork (top-aligned, zero orphaned headings) | BookingController, SavedPlacesController, `riderRecentDestinationsProvider`, device-location controller and P9 engagement unread count | Maps need platform support, Google Maps configuration and GPS permission. Configured Home uses actual Home/Work saved records, never conflates unrelated saved places with Recent destinations, and omits empty sections cleanly. Demo landmarks remain in offline mode | current_location_map_test, rider_v2_adaptive_accessibility_test, heritage_targeted_qa_corrections_test |
| `/rider/destination` — DestinationSelectionScreen | Heritage journey search and intermediate-stop editor | BookingController (up to three stops), PlaceSelectionController and RouteController; configured Supabase places Edge operations for autocomplete, details, geocoding and routing | Session and configured Google services required for live search. Demo locations and mock route/place adapters are offline fixtures. Configured shortcuts use saved records | place_selection_controller_test, rider_v2_adaptive_accessibility_test, route progression tests |
| `/rider/pickup` — PickupSelectionScreen | Heritage pickup confirmation | Same endpoint controllers and booking draft, with Geolocator permission and source-tagged place selection | Manual/search fallback if map or GPS unavailable. No persisted booking until authoritative fare operation | current_location_map_test, location_selection_map_test, place_selection_controller_test |
| `/rider/vehicle` — VehicleTypeSelectionScreen | Heritage vehicle cards and pinned confirmation | BookingController, RouteController and riderPaymentSelectionProvider | Requires settled endpoints and current route. Catalogue still comes from MockData.vehicleTypes; selection or indicative UI amount is no fare authorization | route_progression_test, place_selection_controller_test, rider_payment_selection_test |
| `/rider/fare` — FareEstimateScreen | Heritage fare presentation mixed with recovery controls | FareRepository via fare Edge function, canonical booking/quote reads, PendingFareLockController and rider-scoped local command journal | Configured live Rider, current route, supported payment and canonical quote evidence; pending commands reconcile before resume. No durable quote from visual amounts | rider_booking_provider_test and fare lock, recovery and compatibility suites |
| `/rider/payment-method` — PaymentMethodScreen | Shared payment choice | Route carries optional booking ID/version. Provider-owned selection and canonical confirmation own authorization | Card choice is not payment authorization or live checkout; the Phase 7 matching path is Cash-only | payment_method_screen_authority_test, rider_payment_selection_test |
| `/rider/confirmation` — BookingConfirmationScreen | Heritage locked-fare confirmation surface (EN & AR RTL) | PendingFareLockController, FareRepository and confirmed booking reference; `rider_confirm_booking` and original locked booking evidence | Verified own Cash handoff before entering matching. No navigation evidence of an actual assignment. Flag remains off by default | booking handoff and fare lock tests, rider booking search tests |

## Booking, tracking, completion and evidence

| Production route and screen | Heritage presentation | State, owner and authoritative contract | Preconditions and legacy dependencies | Local coverage |
| --- | --- | --- | --- | --- |
| `/rider/cash-searching?booking=…` — CanonicalRideSearchingScreen | Heritage Driver Matching (map + radar pulse + floating route pill + bottom sheet, EN & AR RTL) | RiderSearchController, SupabaseRiderBookingSearchRepository, matching Edge adapter and cancellation coordinator; owner-scoped booking_requests and assigned Trip read | RIDEX_ENABLE_CASH_MATCHING_INTEGRATION must be true. Active owner and exact booking required. Automatic matching requires confirmed reference. Only authorized assigned Trip opens tracking | canonical_rider_router_test with flag on, rider_booking_search_controller_test, canonical searching cancellation tests |
| `/rider/searching` — RideRequestSearchingScreen | Approved Heritage demo matching | Legacy in-memory booking/trip choreography | Configured Rider now returns Home. Offline demo remains | session_route_guards_test, demo lifecycle tests |
| `/rider/canonical-trip?trip=…&booking=…` — CanonicalRiderTripScreen | Heritage Option B map-first arrival/active tracking + Option C completed trip & persistent rating (EN & AR RTL) | RiderTripLifecycleController, SupabaseRiderTripTrackingRepository, RiderTripLocationAdapter (45s freshness + exact trip/driver/rider match), and TripRatingController | Same feature flag and UUID joins. Never fabricates driver coordinates or substitutes pickup/destination; hides unavailable/expired/unauthorized driver markers with honest localized status. Distinguishes arrival ETA (`Calculating`), `Arrived`, and booked passenger journey duration (`Est. trip`). Preserves independent Rider GPS | canonical_rider_trip_resume_test, canonical_rider_trip_read_recovery_test, heritage_targeted_qa_corrections_test |
| `/rider/trip`, `/rider/completed`, `/rider/rating` — RiderActiveTripScreen, TripCompletionScreen, RatingScreen | Heritage demo arrival, tracking and completion | ActiveTripController and MockTrip; demo rating has no durable authority | Configured Rider redirects to Home or Activity. Never synthesizes a canonical ID from demo state | session_route_guards_test and demo lifecycle tests |
| `/rider/rating/:tripId`, `/rider/ratings` — P9TripRatingSubmissionRoute, P9TripRatingHistoryRoute | Heritage Option C persistent rating submission (EN & AR RTL) | TripRatingController and SupabaseTripRatingBridge; rider_create_rating and user_list_ratings/user_get_rating | App and SDK sessions must match. Server requires owner and completed trip, validates input, rejects duplicates. No fallback success. Hosted persistence remains to be verified | supabase_rating_adapter_test, trip_rating_controller_test, trip_rating_submission_authorization_test |
| `/history` — RoleAwareHistoryRoute → RiderCanonicalHistoryScreen | Heritage Activity | RiderHistorySummaryReader and SupabaseRiderHistorySummaryRepository with paginated user_trip_history_v1 and participant reads | Exact authenticated Rider, active matched SDK session, RLS. Missing repository fails closed, including in demo | rider_history_runtime_navigation_test, supabase_rider_history_summary_repository_test |
| `/history/:tripId` — RoleAwareTripDetailsRoute → RiderCanonicalHistoryDetailScreen | Heritage details and receipt actions | Canonical summary plus financial readers. Exact participant trip, payment and receipt evidence before local PDF. Support link carries exact trip ID | Verified cash/card evidence is required for claims and export. No visual estimate or demo receipt | rider_history_payment_presentation_test, exact detail and history runtime tests |
| `/rider/canonical-payment`, `/rider/payment-status/:tripId` — RiderCanonicalTripDetailScreen, RiderPaymentStatusScreen | Canonical financial support surfaces; auxiliary flow parity pending | RiderCanonicalTripDetailRepository and RiderPaymentReadController; user_trip_payment_summary, user_trip_receipt_summary and user_canonical_payment_record | Matched authenticated participant, authorized exact locators, canonical financial evidence. Payment read does not initiate or settle payment | rider_canonical_trip_detail_test and payment authority tests |

## Engagement and account

| Production route and screen | Heritage presentation | State, owner and authoritative contract | Preconditions and legacy dependencies | Local coverage |
| --- | --- | --- | --- | --- |
| `/rider/saved-places` — SavedPlacesScreen | Heritage Saved Places | SavedPlacesController, HybridSavedPlacesStorage, and durable account-scoped `PendingSavedPlaceDeletionsStorage` (`ridex_saved_places_pending_deletes_v1_<userId>`) + `rider_list/upsert/delete_saved_place` RPC family | Offline deletions survive restarts, never resurrect on reconnect or lost delete responses, and yield deterministically to strictly newer concurrent server edits. Account switching isolates pending deletions. Hosted migration pending | batch6_saved_places_notifications_test, batch6_backend_realtime_test, heritage_targeted_qa_corrections_test |
| `/notifications`, `/rider/notifications` — NotificationsScreen, P9EngagementNotificationsRoute | Heritage engagement inbox | EngagementNotificationController and SupabaseEngagementNotificationBridge, user_list/get_notifications and unread/mark RPCs; Realtime invalidation | Configured Rider alias leads to P9 route and fails closed if authority missing. Offline demo uses session MockData. Publication pending hosted verification | rider_notifications_settings_test, batch6_backend_realtime_test, P9 authorization tests |
| `/rider/profile` — RiderProfileScreen | Heritage Account | currentProfileProvider, SessionController, SupabaseRiderProfileHelpBridge; owner users read and display_name update. Private avatar repository and rider_completed_ride_count | Profile/session match; photo activation and ride count need prepared migrations. Missing count is unavailable. Photos use private Storage RLS and signed URLs | batch7_account_settings_help_test, batch7_avatar_notification_preferences_test, Batch 7 PostgreSQL and Storage verification |
| `/settings` — SettingsScreen | Heritage Rider settings | Shared theme/locale controllers, account-scoped local badge preference and Geolocator settings interface | Device storage only. Badge does not mute server messages. Driver applications, email/SMS preferences, and background push remain unsupported here | appearance_settings_test, rider_notifications_settings_test, batch7_account_settings_help_test |
| `/rider/profile-help?tripId=…` — P9RiderProfileHelpRoute → HeritageHelpSupportScreen | Heritage Help & Support | RiderWorkspaceController and SupabaseRiderProfileHelpBridge; user_create_help_request, user_list_help_requests and user_get_help_request. Latest Ride from canonical history | Matched active Rider and exact authorized trip if attached. Server idempotency, validation and owner scope. No mock successful submission in configured mode | batch7_account_settings_help_test, rider_history_runtime_navigation_test, PostgreSQL and local REST |

## Checkpoint and failure investigation

Phase A verification uses a detached checkout of the exact committed checkpoint
plus the Phase A edits. The original working tree was already dirty. The
legacy `heritage_rider_capture_test.dart` rewrite and its local const correction,
Batch 3–6 capture harnesses, and prior visual audit files were excluded. The committed baseline also exposed stale pickup and payment test expectations. The existing local corrections to those two tests were verified and reused in the isolated final suite. Their working-tree copies were preserved. Batch 7 native evidence has a committed
`batch7_capture_test.dart` harness. The prior full-suite numbers came from the
mixed checkout and are historical evidence. Reproduction for Phase A requires
only the checkpoint and the Phase A diff.

| Preserved failure | Cause and Phase A correction |
| --- | --- |
| map unavailable keeps search fallback message visible | Earlier wording was replaced by the approved visible fallback copy. Updated exact text assertion and preserved absence of exceptions. |
| direct vehicle selection stays blocked while an endpoint resolves | Obsolete ElevatedButton selector. Now checks the keyed Heritage CTA's disabled and re-enabled tap callback through reverse-geocoding completion. |
| direct vehicle selection stays blocked during prediction details | Same selector issue. Preserves the blocked/re-enabled assertions around details completion. |
| direct vehicle selection stays blocked during forward geocoding | Same selector issue. Preserves the blocked/re-enabled assertions around forward geocoding completion. |
| vehicle progression stays disabled until route is ready | Obsolete AppButton selector. Now checks the keyed CTA while the route is pending and again after the repository resolves it. |
| rider tab screens follow dark mode at 430x932 | Saved Places remained loading in the offline widget harness because it lacked a deterministic persistence adapter. It now uses MemorySavedPlacesStorage and still traverses every tab, checks Dark Mode, and asserts no exceptions. |

All six reproduced on Batch 6 commit `4ffc69e`, after earlier Heritage batches
had already landed. That baseline does not establish that they predate the
whole Heritage implementation. The changed selectors and fixture explain the
reproduced failures without weakening behavior assertions.

## Remaining integration dependencies and Phase B recommendation

- Keep Cash matching and canonical tracking disabled by default until the
  gated route, ownership and recovery checks pass alongside hosted acceptance.
  Complete approved matching, arrival, active-trip, full completion and
  persistent rating presentation on canonical data owners. Do not bridge
  them through MockTrip or use a location fallback as position evidence.
- Verify real Google Maps, Places, route geometry and foreground GPS and derive
  reliable recents from authorized history only if approved. The vehicle
  catalogue still needs a verified product-data contract. Preserve
  authoritative fare locks, cancellation, terminal state and receipt gates.
- Verify configured auth recovery redirects, exact booking recovery across
  restarts, and persisted rating, financial and support evidence against the
  authorized integration environment. See the [backlog](HERITAGE_INTEGRATION_BACKLOG.md)
  for undeployed migrations, foreground Realtime, cross-device Saved Places,
  avatar physical-device checks, and deferred applications and push.

## Reproduction

- Use a clean worktree of the Phase A baseline plus the reviewed Phase A diff.
  The staged index was empty at the baseline. The legacy capture rewrite and its
  local constructor fix were outside the verification worktree.
- Run `flutter analyze --no-pub` and `flutter test --no-pub --reporter expanded`.
  Run `test/canonical_rider_router_test.dart` again with
  `--dart-define=RIDEX_ENABLE_CASH_MATCHING_INTEGRATION=true`.
- The native harness is
  [rider_phase_a_capture_test.dart](../../../integration_test/rider_phase_a_capture_test.dart).
  Set `RIDEX_SMOKE_OUTPUT_DIR` to a location outside the checkout. Run
  `flutter drive -d emulator-5554 --driver=test_driver/rider_demo_smoke_driver.dart --target=integration_test/rider_phase_a_capture_test.dart --dart-define=RIDEX_ENABLE_CASH_MATCHING_INTEGRATION=true --dart-define=SUPABASE_URL=https://fixture.invalid --dart-define=SUPABASE_PUBLISHABLE_KEY=fixture-only`.
  Initialize Flutter plugin metadata first. The harness uses the actual
  router and in-process fixtures, overrides the Supabase client to null, and
  makes zero hosted calls.
- Native captures, comparisons and logs are in the Windows Documents
  folder under `RideX Evidence/Heritage Phase A`. The archive preserves 12
  native screenshots at 1080×2400 and 420 dpi across four theme/locale modes.
  The six comparisons use the archived Light English and Dark Arabic
  prototype screenshots on the left. They show where canonical data and the
  current status surface differ from prototype demo states.

The gated router pass also exposed a Saved Places provider rebuild issue
during rapid session refresh. The controller observes the user ID rather than
the entire SessionState, derives initial state without reading its own state
during build, and invalidates outstanding loads on rebuild or disposal.
