# Phase 9 ? Driver & Admin UI

## Mission
Own Driver & Admin UI for the Cash-only graduation application.

## Tasks and acceptance

1. **P9-M01** ? Build driver profile, vehicle information and approval status presentations.
   Acceptance: Missing data is labelled unavailable and no values are fabricated as real.
1. **P9-M02** ? Build admin dashboard and driver application review with approve/reject commands.
   Acceptance: Fake contract supports decision success, denial and failure with clear state.
1. **P9-M03** ? Build authorized Trip list/detail and sanitized read-only Cash presentation.
   Acceptance: Unauthorized state is shown; no mutation or invented financial values appear.

## Boundaries

Inspect: `lib/features/profile/presentation/screens/driver_profile_screen.dart`, `lib/features/driver_application/presentation/screens/driver_application_status_screen.dart`, `lib/features/auth/presentation/screens/admin_placeholder_screen.dart`, `lib/features/auth/presentation/widgets/admin_sanitized_payment_card.dart`.

Allowed: `lib/features/p9_driver_admin/` and `test/p9_driver_admin/`.

Out of scope: `supabase/`, concrete Supabase adapters, shared routing/composition, other team namespaces.

## Contracts and offline verification

Define feature-local abstract repository operations for the tasks above, accepting existing IDs and models where possible. Return explicit success, unauthorized, expired and failure states; represent unknown server fields as unresolved contract questions. Provide deterministic in-memory fakes with seeded scenarios, explicit pagination where needed, and no persistence claims. Add unit tests for validation and controller transitions and widget tests for each acceptance state; add offline integration tests for the feature flow using provider overrides.

Branch: `feature/p9-moath-driver-admin`.

## Coordination and scope
Start immediately from the same updated `main`; use the branch named below. Keep Cash-only. Stripe, card providers, production deployment, commercial financial readiness, paid infrastructure, live transactions and unrelated Phase 8 rework are excluded. Preserve existing migrations, session behavior, Riverpod and GoRouter. Do not claim fake data is persisted or invent server response fields.

Each developer owns only the paths listed below. Put new interfaces and deterministic in-memory fakes inside your own feature namespace, reusing existing models where suitable. Fake behavior must cover success, empty, failure and session expiry without network access. Yousuf owns concrete Supabase adapters and all `supabase/` changes. Shared routing and application-level provider composition belong to **Yousuf as final integration owner**: defer these edits until final integration, and hand off entry points and provider overrides. No frontend task depends on backend completion; reconcile contracts at final integration and run acceptance tests together.

## Delivery and PR
Create the branch from updated main, make focused commits, and open a PR to main with task IDs, screenshots where relevant, offline test results, contract signatures, fake limitations and integration instructions. Do not merge another developer's branch or edit their owned paths. Handoff unresolved contract questions to Yousuf; integration owner wires routes/providers after review. Run focused unit/widget tests, `flutter analyze`, and non-live `flutter test`; report skipped live tests explicitly. Never rewrite applied migrations.
