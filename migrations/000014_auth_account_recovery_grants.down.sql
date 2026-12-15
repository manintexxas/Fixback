-- ============================================================
-- FIXBACK AUTH
-- Migration 000014 DOWN
-- Account Recovery Grants
-- ============================================================

BEGIN;

-- Do not silently destroy recovery-grant records.
DO $$
BEGIN
    IF TO_REGCLASS('public.auth_account_recovery_grants') IS NULL THEN
        RAISE EXCEPTION
            'Cannot rollback: auth_account_recovery_grants does not exist';
    END IF;

    IF EXISTS (
        SELECT 1
        FROM public.auth_account_recovery_grants
    ) THEN
        RAISE EXCEPTION
            'Cannot rollback: auth_account_recovery_grants contains records. Review and explicitly clean up records first.';
    END IF;
END;
$$;

-- Remove the users credential-update trigger first.
DROP TRIGGER IF EXISTS users_consume_account_recovery_grant_on_credential_update ON public.users;

DROP FUNCTION IF EXISTS public.users_consume_account_recovery_grant_on_credential_update_fn ();

-- Remove the grant table and its table triggers.
DROP TABLE public.auth_account_recovery_grants;

-- Remove trigger functions.
DROP FUNCTION IF EXISTS public.auth_account_recovery_grants_state_guard_fn ();

DROP FUNCTION IF EXISTS public.auth_account_recovery_grants_source_guard_fn ();

COMMIT;