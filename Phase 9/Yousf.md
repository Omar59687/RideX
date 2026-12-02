# Phase 9 ? Backend & Supabase

## Mission
Own Backend & Supabase for the Cash-only graduation application.

## Tasks and acceptance

1. **P9-Y01** ? Define profile read/update contracts with authorization and validation; preserve existing profile models.
   Acceptance: Owner can update permitted fields; unauthorized updates fail and contracts document exact fields.
1. **P9-Y02** ? Implement notification storage, secure reads, read state and pagination.
   Acceptance: User isolation and durable read state are verified.
1. **P9-Y03** ? Persist ratings with completed Trip ownership checks and duplicate prevention.
   Acceptance: Unauthorized and duplicate submissions fail, including concurrent attempts.
1. **P9-Y04** ? Implement authenticated help submission, list/detail and status.
   Acceptance: Only authorized users access their requests and status persists.
1. **P9-Y05** ? Implement authorized admin driver decisions, Trip visibility and sanitized read-only Cash visibility.
   Acceptance: Non-admin access and financial mutations are rejected; sensitive fields are absent.
1. **P9-Y06** ? Document exact schema, RPC/adapter contracts and integrate reviewed frontend interfaces.
   Acceptance: Migrations are additive; authorization tests pass and frontend handoffs identify all mappings.

## Boundaries

Inspect: `supabase/`, `lib/features/history/data/rider_trip_history_contract.dart`, `lib/features/auth/presentation/providers/admin_payment_providers.dart`.

Allowed: `supabase/`, new concrete integration adapters and backend tests under a dedicated `lib/features/p9_backend/` and `test/p9_backend/`; final integration only: shared routing and app provider composition.

Out of scope: Frontend-owned feature UI, interfaces and fakes; existing applied migrations.

## Contracts and offline verification

Review frontend-owned interfaces before implementing adapters; document operation inputs, outputs, errors, authorization and pagination against actual schema. Use deterministic test doubles for external dependencies; verify database authorization and concurrency with isolated integration tests.

Branch: `feature/p9-yousuf-backend`.

## Coordination and scope
Start immediately from the same updated `main`; use the branch named below. Keep Cash-only. Stripe, card providers, production deployment, commercial financial readiness, paid infrastructure, live transactions and unrelated Phase 8 rework are excluded. Preserve existing migrations, session behavior, Riverpod and GoRouter. Do not claim fake data is persisted or invent server response fields.

Each developer owns only the paths listed below. Put new interfaces and deterministic in-memory fakes inside your own feature namespace, reusing existing models where suitable. Fake behavior must cover success, empty, failure and session expiry without network access. Yousuf owns concrete Supabase adapters and all `supabase/` changes. Shared routing and application-level provider composition belong to **Yousuf as final integration owner**: defer these edits until final integration, and hand off entry points and provider overrides. No frontend task depends on backend completion; reconcile contracts at final integration and run acceptance tests together.

## Delivery and PR
Create the branch from updated main, make focused commits, and open a PR to main with task IDs, screenshots where relevant, offline test results, contract signatures, fake limitations and integration instructions. Do not merge another developer's branch or edit their owned paths. Handoff unresolved contract questions to Yousuf; integration owner wires routes/providers after review. Run focused unit/widget tests, `flutter analyze`, and non-live `flutter test`; report skipped live tests explicitly. Never rewrite applied migrations.
