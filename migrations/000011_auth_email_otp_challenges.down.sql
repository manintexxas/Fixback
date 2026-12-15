BEGIN;

-- ============================================================
-- ROLLBACK MIGRATION 000011
--
-- WARNING:
-- This permanently deletes OTP challenge history,
-- verification states and associated digest records.
--
-- Any future Grant migration referencing this table must
-- be rolled back before this migration.
-- ============================================================

DROP TABLE IF EXISTS public.auth_email_otp_challenges;

DROP FUNCTION IF EXISTS public.validate_auth_email_otp_challenge_identity ();

DROP FUNCTION IF EXISTS public.enforce_auth_email_otp_counter_monotonicity ();

DROP FUNCTION IF EXISTS public.enforce_auth_email_otp_state_transition ();

COMMIT;