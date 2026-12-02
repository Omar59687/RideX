# Phase 8 Staging Cash runtime owner approval

**Runtime reference:** `P8-STAGING-CASH-20261202T091623Z`

**Source:** project owner's message in the current RideX E2E thread titled “RideX Phase 8 — Unblock Staging Cash E2E”. The approval was recorded at **2026-12-02 09:16:23 UTC** when the work resumed. This reference indexes that message. It records the owner's authorization for this test and does not assert an independent review or Phase 8 acceptance.

| Scope | Owner-approved limit |
| --- | --- |
| Project | `jhomdckzclgsxzubwpfq` only, `https://jhomdckzclgsxzubwpfq.supabase.co` |
| Driver | `074ca26e-cd84-435f-9e27-55031621845c` |
| Vehicle | `332b9384-7a70-4f38-9959-8c794103eac8` |
| Authorized operations | Test Cash bookings, offer dispatch, acceptance and decline, trip transitions, Cash completion, and history |
| Test fixtures | Test accounts and test trips only. Existing test Rider `7abfa9bb-6fd3-47bd-ae6c-94bace78b797` |
| Excluded | Real payments, Card, Stripe, and production operations |

The approval applies to the Cash gate configuration in the draft using the debug acceptance entrypoint at `dbde1d1`. Offer commands and Cash completion are explicitly in scope. Existing backend role, vehicle, assignment, and session checks still apply. The Android Maps SDK remains separately gated.
