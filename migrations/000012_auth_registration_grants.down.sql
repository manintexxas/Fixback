BEGIN;

-- ============================================================
-- ROLLBACK MIGRATION 000012
--
-- WARNING:
-- This permanently deletes all Registration Grant records.
-- It also removes database enforcement requiring a grant
-- for new account creation.
-- ============================================================

-- 1. Remove triggers from users.

DROP TRIGGER IF EXISTS users_registration_grant_consumer ON public.users;

DROP TRIGGER IF EXISTS users_email_identity_immutable ON public.users;

-- 2. Remove triggers from registration grants.

DROP TRIGGER IF EXISTS auth_registration_grant_source_guard ON public.auth_registration_grants;

DROP TRIGGER IF EXISTS auth_registration_grant_state_guard ON public.auth_registration_grants;

-- 3. Remove functions.

DROP FUNCTION IF EXISTS public.consume_registration_grant_on_user_insert ();

DROP FUNCTION IF EXISTS public.protect_users_email_identity ();

DROP FUNCTION IF EXISTS public.validate_auth_registration_grant_source ();

DROP FUNCTION IF EXISTS public.enforce_auth_registration_grant_state ();

-- 4. Remove grant records and indexes.

DROP TABLE IF EXISTS public.auth_registration_grants;

COMMIT;