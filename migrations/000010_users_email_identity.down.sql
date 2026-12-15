BEGIN;

-- ============================================================
-- ROLLBACK MIGRATION 000010: USERS EMAIL IDENTITY
--
-- WARNING:
-- This migration permanently deletes linked email identities
-- and their verification timestamps.
-- ============================================================

DROP INDEX IF EXISTS public.users_email_active_ci_uq;

ALTER TABLE public.users
DROP CONSTRAINT IF EXISTS users_email_verification_pair_chk,
DROP CONSTRAINT IF EXISTS users_email_integrity_chk;

ALTER TABLE public.users
DROP COLUMN IF EXISTS email_verified_at,
DROP COLUMN IF EXISTS email;

COMMIT;