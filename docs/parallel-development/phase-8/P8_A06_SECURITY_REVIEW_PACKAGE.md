# P8-A06 independent security review package

Status: **PREPARED — independent reviewer decision pending**

Review target: RideX Phase 8 backend integration and deployment-readiness evidence

Source branch: `test/p8-staging-cash-e2e`

Source commit: `aae20b813fa9ba8fed3f84df927b811260cf9771`

Replay candidate: `187bc49e7150d2b054d146a8f6a9018374ea9459`

This package supports an independent security assessment. It is not itself a review, security certification, hosted deployment approval, or sign-off. The reviewer must be independent of the implementation and must record any scope limitations.

## Evidence supplied

- `P8_LOCAL_BACKEND_INTEGRATION_EVIDENCE.md`: exact runner and test commands, isolation design, 46-migration combined replay, 184 pgTAP results, fake identity lock-wait race, and Deno results (78/78, 31/31, 4/4).
- `P8_LOCAL_BACKEND_INTEGRATION_REVIEW.md`: prior source review and explicit limits. It is input evidence, not the independent sign-off requested here.
- Current source paths `supabase/migrations`, `supabase/functions`, and `supabase/tests` were verified byte-identical to those paths at replay candidate `187bc49e7150d2b054d146a8f6a9018374ea9459`.
- Staging project `jhomdckzclgsxzubwpfq`: 46/46 migration versions and names match the source inventory. Read-only R06-X2 checks found migration `20261028140221`, four private tables, 11 expected immutable/fence triggers, the read/recover RPCs, RLS on all four tables, and no approval-table SELECT access for `authenticated` or `service_role`.
- R06-X2 migration source SHA-256: `5705C994EEDA54F1D4D05DFE699758D2C60DB8E81F39EC582CAD93CCC8940D2F`.
- Integration runner SHA-256: `4392F633AE06D030E2A2149CE0BBA12DDF38495FE357A44F4C6DCB4EEC37893D`.
- Staging Cash-only lifecycle, authorization scope, privacy, payment-provider isolation, and physical History pagination are documented in `P8_STAGING_CASH_HISTORY_CLOSURE.md` and `PHASE_8_TWO_PHONE_E2E_PROGRESS.md`. These are app/acceptance evidence, not a substitute for reviewing SQL security.

## Required independent review scope

Review the exact pinned source, not only the summaries:

1. Migration ordering, duplicate versions, transactional behavior, rollback/forward-fix safety, and combined A02/A03/A04 integration.
2. RLS, grants, object ownership, `SECURITY DEFINER` functions, `search_path`, execute privileges, Auth/session checks, role/blocked-actor handling, and any bypass paths.
3. Privacy equivalence across canonical Rider and Driver reads, including financial fields and receipt linkage.
4. R06-X2 private tables, immutability/fence triggers, read/recover RPC authorization, and the consequences of any absent or divergent target object.
5. Replay/concurrency evidence and what was not exercised.
6. Staging-versus-production boundary and operational controls. No production migration or parity query is authorized by this package.

## Exclusions and known limitations

- The combined replay evidence is a local Docker PostgreSQL replay with network disabled. A fresh hosted Supabase development-branch replay was not run; current Staging migration/catalog parity is read-only evidence, not a clean replay.
- Docker/PostgreSQL was unavailable in the current continuation. A proposed Supabase development branch has a recurring quoted cost of `$0.01344/hour`; owner approval is pending. No branch was created.
- Historical `009`, A02 Card lifecycle and matching races, broad A03 quarantine/concurrency tests, complete R06-X2 recovery/concurrency, hosted actor-isolation tests, and real-provider tests were excluded. See the evidence report for exact rationale.
- R06-X2 current Staging checks passed, but the issue #149 affected project `ykasivejjchupswqyxpm` is INACTIVE and its migration inventory timed out. Production parity remains unknown and unresolved; no wake/unpause or mutation was attempted.
- Backup artifact, sanitized manifest, and isolated restore are not available in this package. Backup/restore readiness remains unverified.
- Cash E2E exercises only the owner-authorized Staging Cash path. It does not establish Card/Stripe/provider safety or hosted financial readiness.
- Android native Maps tiles are separately pending the Android-restricted key from Yousuf.

## Reviewer determination — to be completed by the independent reviewer

- Reviewer name / organization: **PENDING**
- Independence and conflict statement: **PENDING**
- Reviewed source commit: **PENDING**
- Review date: **PENDING**
- Findings (severity, exact file/object, evidence, disposition): **PENDING**
- Exclusions accepted or additional evidence required: **PENDING**
- Decision: **PENDING — do not treat this package as approval**
- Reviewer signature / traceable approval reference: **PENDING**
