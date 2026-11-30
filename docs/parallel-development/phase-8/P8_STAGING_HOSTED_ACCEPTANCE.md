# RideX Phase 8 — Isolated Hosted Staging Acceptance Ledger

Date: 2026-11-30. **Staging only; not final Phase 8 E2E acceptance.**

## Exact targets and source

- Staging Supabase project: `RideX-Phase8-Staging`, ref `jhomdckzclgsxzubwpfq`, `ap-south-1`, `https://jhomdckzclgsxzubwpfq.supabase.co`.
- Protected original: `ykasivejjchupswqyxpm`, confirmed `INACTIVE`; unchanged.
- GitHub `main` unchanged. Staging SQL source: `fix/p8-driver-history-contract-regression` at `496cc2dbc397a1920affec0403135ebd75a80f0f`, inherited by this docs branch.
- Hosted migrations installed by the owner using CLI `supabase@3.4.0 db push --remote=jhomdckzclgsxzubwpfq --skip-vault` after a 46-file dry run. Operator command output showed `Finished supabase db push`.
- A subsequent direct Supabase migration-history read confirmed **46/46 source versions**, starting `001` and ending `20261122114843`; 26 public application tables present, 26/26 with RLS enabled.

## Verified staging configuration — read-only follow-up

| Control | Verified status |
| --- | --- |
| Card matching gate `private.p8_card_matching_gate` | `enabled=false` |
| Legacy Stripe/Card execution or test-provider activation | **Not activated or tested** |
| Auth users, Trips, Bookings immediately after migration | 0 / 0 / 0 |
| Realtime `supabase_realtime` publication | Exactly `public.trips`, `public.trip_status_events`, `public.driver_locations`; INSERT/UPDATE only |
| Realtime action | Executed unchanged `supabase/deferred/p7_realtime_owner_approved_activation.sql` with staging-specific approval guard; subsequent SQL verified publication flags and exact membership |
| `pg_cron` | Extension 1.6.4 installed on staging |
| `ridex-p7-matching-expiry` | Activated using unchanged `supabase/deferred/p7_expiry_cron_owner_approved_activation.sql`; every 5 seconds; Postgres owner, isolated staging |
| Cron runtime observation | At least 12 successful executions, 0 failed at the recorded observation; non-mutating on empty bookings |
| Edge Functions | `places`, `fare`, `cash-matching` deployed ACTIVE v1; `verify_jwt=true` for all |
| Functions intentionally NOT deployed | `card-authorization`, `card-matching`, `stripe-test-intent`, `stripe-test-webhook` |
| Supabase publishable keys | Legacy anon and modern default publishable keys present. **No key values recorded in this file.** |
| Staging Edge Function default env | Platform documentation supplies `SUPABASE_URL`, `SUPABASE_PUBLISHABLE_KEYS`, and `SUPABASE_SECRET_KEYS`. Hosted HTTP auth/DB calls still need live verification. |

## Security review — do not hide residual findings

- 26/26 public application tables have RLS enabled; 20 policies in public. This is an **infrastructure observation**, not proof all role/row boundaries are correct.
- Security Advisor reported 16 no-policy RLS tables (including intentionally private/denied financial evidence tables) and **42 authenticated-callable SECURITY DEFINER functions**. Those are *warnings requiring an RPC-by-RPC authorization review*; do not indiscriminately grant policies or revoke execution based only on the lints. Reference:
  - https://supabase.com/docs/guides/database/database-linter?lint=0008_rls_enabled_no_policy
  - https://supabase.com/docs/guides/database/database-linter?lint=0029_authenticated_security_definer_function_executable
- No changes made to role grants or existing RLS policies during staging setup.
- Supabase performance advisor flags unindexed foreign keys for separate evaluation, not a reason to add unreviewed indexes before E2E.

## Remains blocked / NOT claimed

1. **HTTP Auth + Edge E2E:** Create test-only, verified Rider and approved Driver Auth identities using the real Auth flow. Verify blocked/foreign/stale actor refusal. Do not insert `auth.users` directly.
2. **Server-only Google credentials:** Supply appropriately API-restricted `GOOGLE_PLACES_API_KEY` and `GOOGLE_ROUTES_API_KEY` through **Staging Edge Function Secrets** only. These values are not in this source tree and were not copied from the original project. Without them, location search/route and quote integrations may reject requests safely.
3. **Flutter Staging client:** Create the ignored root `.env.json` on the dedicated staging worktree using `.env.example.json`. Use the Staging URL and the staging **publishable** key only, never a service-role/secret key. Supply an Android-restricted Maps SDK key for the signing SHA-1 if map testing is needed. Check `flutter test` and `flutter analyze`; **the latest Driver History test-fix SHA has not been proven green in CI**.
4. **Cash matching runtime gate:** `RIDEX_ENABLE_CASH_MATCHING_INTEGRATION` defaults OFF; enable only for supervised staging acceptance. Confirm Driver composition gate and both real physical devices/actors; do not turn on Card or Stripe.
5. **Realtime/cron true runtime:** Publication and Cron catalog checks passed, but WebSocket delivery, PostgREST, JWT session validation, GPS location and matching cancellation/timeouts with actual actors still require tests. Test logged Cron behavior under due bookings.
6. **Functional E2E:** Rider quote -> Cash booking -> searching -> Driver offer/accept -> Trip tracking/GPS -> canonical completion -> Rider + Driver History exact Trip IDs. Collect sanitized evidence and verify no prohibited financial mutations.
7. **Original deployment/merge:** No authorized migration, rollout, restore, or source change to the protected original project or `main`. Do not call Phase 8 complete before these gates pass.

## Developer next steps (never expose keys)

Use the existing separate `ridex-p8-staging` worktree; do not reset the owner’s `omar` checkout. After updating this documentation branch, copy `.env.example.json` to ignored `.env.json` locally and put in:

- `SUPABASE_URL`: `https://jhomdckzclgsxzubwpfq.supabase.co`
- `SUPABASE_PUBLISHABLE_KEY`: **staging publishable default key**, obtained privately from the staging dashboard Settings > API Keys.
- `GOOGLE_MAPS_ENABLED`: `false` for a safe initial authentication-only smoke run; then `true` with a proper Android-restricted `GOOGLE_MAPS_API_KEY` for Maps/GPS acceptance.

Verify `.env.json` is ignored by Git. Start with `flutter pub get`, `flutter test --concurrency=1` and `flutter analyze` on the staging checkout. Start the supervised Cash build only after successful source/identity verification; preserve all fail-closed gates and the Card-disabled state.

**Hosted staging activation and deploy are not proof of financial settlement readiness.** No provider dispatch, Card authorization, webhook reconciliation or live Stripe calls have been performed.
