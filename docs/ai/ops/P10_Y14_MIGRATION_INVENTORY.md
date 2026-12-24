# P10-Y14 migration inventory

This inventory records the repository migration order only. No hosted migration history was queried or changed, so hosted pending/applied state is unverified. Apply migrations in this ascending lexical order after reviewing each deployment gate.

Repository migration files: 54

01. `001_create_users_and_profiles.sql`
02. `002_enable_rls_and_policies.sql`
03. `003_create_auth_signup_trigger.sql`
04. `004_enforce_role_authorization_boundary.sql`
05. `005_phase3_core_security_foundation.sql`
06. `006_phase3_driver_assets_availability.sql`
07. `007_phase3_booking_fare_matching_foundation.sql`
08. `008_phase3_trip_cash_change_foundation.sql`
09. `009_phase3_payment_receipt_foundation.sql`
10. `010_phase3_payment_state_verification_hardening.sql`
11. `011_phase3_driver_location_foundation.sql`
12. `012_phase3_support_feedback_notification_foundation.sql`
13. `013_phase3_rls_rpc_hardening.sql`
14. `014_phase3_driver_lifecycle_reconciliation.sql`
15. `015_phase3_driver_lifecycle_verification_hardening.sql`
16. `016_phase3_driver_lifecycle_concurrency_correction.sql`
17. `017_phase3_trip_payment_concurrency.sql`
18. `018_phase3_fare_payment_attempt_hardening.sql`
19. `019_phase3_safe_exposure_hardening.sql`
20. `020_phase3_driver_finance_exposure_correction.sql`
21. `021_phase3_post_merge_hardening.sql`
22. `022_phase3_final_payment_lifecycle_remediation.sql`
23. `023_repair_rider_signup_bootstrap.sql`
24. `024_guard_driver_location_recorded_at.sql`
25. `025_phase5_pricing_and_quote_lock.sql`
26. `026_harden_rider_fare_quote_lock.sql`
27. `027_phase6_admin_payment_read_rpc.sql`
28. `20261026170603_phase6_stripe_test_dispatch_reservation.sql`
29. `20261027192343_phase6_r06_card_fixture_retirement_guard.sql`
30. `20261028140221_phase6_r06_x2_guarded_reserved_recovery.sql`
31. `20261028150000_cash_only_rider_booking_confirmation.sql`
32. `20261104082240_p7_a02_driver_availability_safeguards.sql`
33. `20261104090127_p7_a03_nearby_driver_candidates.sql`
34. `20261104100311_p7_a04_offer_lifecycle_atomic_acceptance.sql`
35. `20261111095410_rider_matching_request_guard.sql`
36. `20261111103410_p7_matching_expiry_scheduler.sql`
37. `20261119141631_p8_a02_local_gated_card_matching.sql`
38. `20261119143812_p8_a02_card_matching_gate_read.sql`
39. `20261119150647_p8_a02_trusted_card_commands.sql`
40. `20261119153055_p8_a02_session_bound_authorization.sql`
41. `20261119153524_p8_a03_webhook_quarantine.sql`
42. `20261120123124_p8_a03_webhook_event_allowlist.sql`
43. `20261120125729_p8_a03_shared_webhook_admission.sql`
44. `20261120130359_p8_a03_quarantine_reconciliation_context.sql`
45. `20261122113114_p8_a04_financial_reads.sql`
46. `20261122114843_p8_a04_legacy_read_privacy.sql`
47. `20261203120000_p9_y01_profile_authorization.sql`
48. `20261203130000_p9_y02_notification_contracts.sql`
49. `20261203140500_p9_y03_secure_ratings.sql`
50. `20261203150000_p9_y04_secure_help_requests.sql`
51. `20261203160000_p9_y05_secure_admin_contracts.sql`
52. `20261221090000_p10_y08_canonical_stop_progression.sql`
53. `20261221100000_p10_y13_driver_application_submission.sql`
54. `20261221110000_p10_y14_trusted_recovery_payment_reconciliation.sql`
