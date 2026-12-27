# Cross-Role Implementation Plan: Rider-to-Driver Application Workflow

> **Status:** Audit & Planning Document (Batch 7 Section 7). **NOT** deployed or implemented in Batch 7; reserved for the cross-role Driver/Admin integration phase.

## 1. Current Backend & Routing Audit

Inspecting `supabase/migrations/001_create_users_and_profiles.sql`, `004_enforce_role_authorization_boundary.sql`, `20261203120000_p9_y01_profile_authorization.sql`, `lib/app/router/app_router.dart`, and `lib/features/driver_application/presentation/screens/driver_application_status_screen.dart`:

| Capability | Current State | Gap |
|---|---|---|
| Role boundary | `public.users.role` is immutable to clients (`rider` / `driver` / `admin`); `driver_profiles` is only created at driver signup. | No secure server-side workflow exists for an existing authenticated `rider` to apply for driver access. |
| Application storage | `driver_profiles` stores `approval_status` (`pending` / `approved` / `rejected`), `vehicle_make`, `vehicle_model`, `plate_number`. | No `public.driver_applications` table for in-flight rider applications, submitted document references, or admin `rejection_reason` + resubmission counter. |
| Document uploads | No Supabase Storage bucket or RLS policies for driver license / vehicle registration / ID documents in `supabase/migrations/`. | Requires private `driver-documents` bucket scoped to `auth.uid()` + admin reviewers. |
| Retaining Rider access while pending/rejected | Currently `DriverApplicationStatusScreen` only displays for `role == RideRole.driver` accounts; router redirects non-approved drivers away from Rider routes. | Keeping `users.role = 'rider'` until Admin approval naturally preserves full Rider access while `driver_applications.status in ('pending', 'rejected')`. |
| Admin promotion | Admin RPCs (`20261203160000_p9_y05_secure_admin_contracts.sql`) approve/reject existing `driver_profiles` rows. | Requires a `SECURITY DEFINER` Admin RPC `admin_review_driver_application(application_id, decision, rejection_reason)` that atomically promotes `users.role = 'driver'` (or dual-role flag), inserts `driver_profiles`, and writes an audit record. |

## 2. Planned Secure Implementation (Cross-Role Phase)

1. **Migration `p10_driver_applications.sql`**:
   - Create `public.driver_applications` (`id`, `applicant_user_id` FK `public.users(id)`, `status` enum `pending|approved|rejected`, `vehicle_make`, `vehicle_model`, `vehicle_year`, `plate_number`, `document_paths jsonb`, `rejection_reason text`, `resubmission_count smallint`, `reviewed_by_admin_id`, `created_at`, `updated_at`).
   - Partial unique index: at most one active `pending` application per `applicant_user_id`.
   - Session-bound RLS: applicant can `SELECT` own applications; mutations go strictly through `SECURITY DEFINER` RPCs (`rider_submit_driver_application`, `rider_resubmit_driver_application`, `admin_review_driver_application`).
2. **Private Document Storage**:
   - Create private `driver-documents` Storage bucket with path-prefix RLS (`(storage.foldername(name))[1] = auth.uid()::text`) and size/MIME limits.
3. **Flutter Entry Point**:
   - Account & Settings `Become a driver` opens the Rider-to-Driver application flow prefilled with authenticated `AppUser.name` & `AppUser.email`, showing live `pending` / `rejected` status + `rejection_reason` + Resubmit action while preserving full Rider access.
   - Zero client-side role escalation (`users.role` is never mutated from Flutter).
