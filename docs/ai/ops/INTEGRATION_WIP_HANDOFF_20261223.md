# RideX integration WIP handoff — 2026-12-23

## State

- Branch: `integration/p10-heritage-20261223`
- HEAD before this WIP checkpoint: `3c2b2696cf53eee54fc9410f12b163e4b8408ab7`
- Based on `origin/main`, ahead 17 commits.
- Integration work and the existing Phase 10 edits are preserved. This checkpoint is local only; it has not been pushed or merged.
- Docker is running. No containers, volumes, Android AVD data, credentials, or hosted Supabase were changed.
- Disk space at handoff: approximately 44 GiB free; stop verification if it falls below 15 GiB.

## Latest full Flutter run

The latest full run before the focused corrections completed with 3,912 passing tests and 10 failure events across these nine test cases:

1. `batch3_vehicle_fare_matching_test.dart` — fare assertion expected a JOD value although the canonical test fixture has no authoritative fare; the legacy matching test attempted navigation without a GoRouter.
2. `driver_profile_screen_test.dart` — profile did not expose the verified session name/approval and canonical workspace entry while account details were unavailable.
3. `driver_trip_history_navigation_test.dart` — canonical trip detail did not show the fare snapshot and payment method.
4. `heritage_targeted_qa_corrections_test.dart` — missing, stale, and unauthorized driver locations did not consistently expose an unavailable state.
5. `rider_booking_flow_test.dart` — expected the simplified destination title after restoring the Heritage screen.
6. `rider_home_heritage_test.dart` — configured test environment did not seed the demo recent destinations expected by the RTL fixture.
7. `rider_v2_adaptive_accessibility_test.dart` — expected unsupported Standard category and a demo driver flow despite unavailable canonical fare.
8. `rider_v2_adaptive_accessibility_test.dart` — compact large-text destination action needed to be brought into view before tapping.

The first focused pass after those corrections narrowed the remaining failures to:

- `heritage_targeted_qa_corrections_test.dart`, Task 2 & 3: the fresh-location case still found the unavailable-location key.
- `rider_home_heritage_test.dart`, “Rider Home supports Dark Arabic RTL without layout exceptions”: the Abdali demo place was absent from the fixture.

Corrections for both were made after that focused run. The map fallback now exposes the unavailable key only when location is not fresh, and the RTL test now seeds loaded empty saved places plus the demo destinations. The first rerun then stopped at a compile error caused by a const widget around a conditional; that const was removed. **Those final two focused tests have not yet been rerun.**

Other focused changes made since the full run:

- Restored the Heritage destination selection screen from `origin/feature/heritage-integration`, retaining its canonical Places providers.
- Stopped canonical booking polling at soft timeout, restored pickup feedback and explicit arrival-ETA calculation state.
- Restored Heritage route/vehicle layout using only canonical Economy, Comfort, and XL categories.
- Forwarded driver-support trip/topic query parameters and routed driver completion through the Heritage Cash screen backed by existing canonical finance providers.
- Added authorized trip-fare snapshot and payment-method labels to Driver history while explicitly separating trip fare from payout/receipt data.
- Updated obsolete demo-flow test expectations to reject fabricated fares/trips.

## Verification checkpoint

- `flutter analyze`: passed before the last map/history/profile edits; rerun after focused tests.
- Full Flutter suite: not rerun after the focused corrections.
- Database migration replay/security/concurrency results from the earlier checkpoint were preserved; no migrations or database tests changed during the final Flutter corrections. The migration sources remain in this worktree.
- Android APK build: not run during this resumed checkpoint.
- No source verification result establishes Y16 completion.

## Exact next steps

1. Check disk free space and ensure no Dart/Flutter/Gradle process is active.
2. Run only the two remaining focused tests:
   - `flutter test --no-pub test/heritage_targeted_qa_corrections_test.dart --plain-name 'Task 2 & 3 â€” Driver Location & ETA Accuracy hides missing, stale, and unauthorized driver locations and never uses booked duration as arrival ETA'`
   - `flutter test --no-pub test/rider_home_heritage_test.dart --plain-name 'Rider Home supports Dark Arabic RTL without layout exceptions'`
3. Fix only failures from those focused runs. Then run analyzer, the full Flutter suite once, database tests only if backend files changed, and the combined Android APK build. Keep disk above 15 GiB.
4. Review the final staged diff for secrets, generated plugin registrants, lost Heritage UI, Phase 10 driver workflow/authorization, migration ordering, and the previously uncommitted Phase 10 files.
5. Only after all mandatory checks pass, continue the authorized PR/merge workflow. Do not push or merge this WIP checkpoint while checks fail.
