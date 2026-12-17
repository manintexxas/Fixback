-- FIXBACK AUTH
-- Migration 000025: authenticated account settings credential grants.
--
-- Settings credential updates are authorized by a valid authenticated access
-- token and (for password changes) verification of the current password in the
-- application service. A short-lived, transaction-local database grant lets
-- the existing credential guard distinguish this path from untrusted writes.
BEGIN;

CREATE TABLE public.auth_account_settings_grants (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id UUID NOT NULL REFERENCES public.users(id) ON DELETE RESTRICT,
    issued_at TIMESTAMPTZ NOT NULL DEFAULT clock_timestamp(),
    expires_at TIMESTAMPTZ NOT NULL,
    consumed_at TIMESTAMPTZ NULL,
    CONSTRAINT auth_account_settings_grants_expiry_chk
        CHECK (expires_at > issued_at),
    CONSTRAINT auth_account_settings_grants_state_chk
        CHECK (consumed_at IS NULL OR consumed_at >= issued_at)
);

CREATE UNIQUE INDEX auth_account_settings_grants_active_user_uq
    ON public.auth_account_settings_grants(user_id)
    WHERE consumed_at IS NULL;

CREATE INDEX auth_account_settings_grants_expiry_idx
    ON public.auth_account_settings_grants(expires_at)
    WHERE consumed_at IS NULL;

CREATE OR REPLACE FUNCTION public.users_consume_account_recovery_grant_on_credential_update_fn()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $function$
DECLARE
    v_grant_id UUID;
BEGIN
    IF NEW.username IS NOT DISTINCT FROM OLD.username
       AND NEW.password_hash IS NOT DISTINCT FROM OLD.password_hash THEN
        RETURN NEW;
    END IF;

    IF NEW.status IS DISTINCT FROM 'ACTIVE'
       OR NEW.deleted_at IS NOT NULL THEN
        RAISE EXCEPTION
            'Credentials can only be changed on an active account'
            USING ERRCODE = '23514';
    END IF;

    -- Prefer the short-lived Settings grant. It is created in the same
    -- transaction only after the authenticated settings service has checked
    -- the user's account state and required password proof.
    UPDATE public.auth_account_settings_grants
    SET consumed_at = clock_timestamp()
    WHERE user_id = NEW.id
      AND consumed_at IS NULL
      AND expires_at > clock_timestamp()
    RETURNING id INTO v_grant_id;

    -- Preserve the pre-existing verified-email recovery path.
    IF v_grant_id IS NULL THEN
        UPDATE public.auth_account_recovery_grants
        SET
            status = 'CONSUMED',
            grant_digest = NULL,
            consumed_at = clock_timestamp(),
            consumed_user_id = NEW.id,
            updated_at = clock_timestamp()
        WHERE user_id = NEW.id
          AND status = 'ACTIVE'
          AND expires_at > clock_timestamp()
        RETURNING id INTO v_grant_id;
    END IF;

    IF v_grant_id IS NULL THEN
        RAISE EXCEPTION
            'Credential update requires a valid Settings or recovery grant'
            USING ERRCODE = '23514';
    END IF;

    RETURN NEW;
END;
$function$;

COMMENT ON TABLE public.auth_account_settings_grants IS
    'Short-lived, one-use database authorization markers for authenticated Settings credential changes. The marker is inserted and consumed within one transaction.';

COMMIT;
