# Phase 9 ? Notifications & Ratings

## Mission
Own Notifications & Ratings for the Cash-only graduation application.

## Tasks and acceptance

1. **P9-S01** ? Build rider and driver notification list/detail, unread and mark-all-read interaction.
   Acceptance: Fake state updates deterministically for both roles.
1. **P9-S02** ? Handle notification loading, empty, error, pagination and retry.
   Acceptance: All states and page boundaries are tested offline.
1. **P9-S03** ? Build completed Trip rating submission and authorized history presentation.
   Acceptance: Submission progress and errors are visible; repeated submission is prevented locally and backend duplicate rejection is handled.

## Boundaries

Inspect: `lib/features/ratings/presentation/screens/rating_screen.dart`, `lib/core/widgets/rating_selector.dart`, `lib/features/trips/presentation/screens/trip_completion_screen.dart`.

Allowed: `lib/features/p9_engagement/` and `test/p9_engagement/`.

Out of scope: `supabase/`, concrete Supabase adapters, shared routing/composition, other team namespaces.

## Contracts and offline verification

Define feature-local abstract repository operations for the tasks above, accepting existing IDs and models where possible. Return explicit success, unauthorized, expired and failure states; represent unknown server fields as unresolved contract questions. Provide deterministic in-memory fakes with seeded scenarios, explicit pagination where needed, and no persistence claims. Add unit tests for validation and controller transitions and widget tests for each acceptance state; add offline integration tests for the feature flow using provider overrides.

Branch: `feature/p9-sana-notifications-ratings`.

## Coordination and scope
Start immediately from the same updated `main`; use the branch named below. Keep Cash-only. Stripe, card providers, production deployment, commercial financial readiness, paid infrastructure, live transactions and unrelated Phase 8 rework are excluded. Preserve existing migrations, session behavior, Riverpod and GoRouter. Do not claim fake data is persisted or invent server response fields.

Each developer owns only the paths listed below. Put new interfaces and deterministic in-memory fakes inside your own feature namespace, reusing existing models where suitable. Fake behavior must cover success, empty, failure and session expiry without network access. Yousuf owns concrete Supabase adapters and all `supabase/` changes. Shared routing and application-level provider composition belong to **Yousuf as final integration owner**: defer these edits until final integration, and hand off entry points and provider overrides. No frontend task depends on backend completion; reconcile contracts at final integration and run acceptance tests together.

## Delivery and PR
Create the branch from updated main, make focused commits, and open a PR to main with task IDs, screenshots where relevant, offline test results, contract signatures, fake limitations and integration instructions. Do not merge another developer's branch or edit their owned paths. Handoff unresolved contract questions to Yousuf; integration owner wires routes/providers after review. Run focused unit/widget tests, `flutter analyze`, and non-live `flutter test`; report skipped live tests explicitly. Never rewrite applied migrations.
