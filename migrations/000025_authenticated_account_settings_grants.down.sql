-- Roll back authenticated Settings grants while preserving the original
-- verified-email recovery grant requirement.
BEGIN;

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

    IF v_grant_id IS NULL THEN
        RAISE EXCEPTION
            'Credential update requires an active account recovery grant'
            USING ERRCODE = '23514';
    END IF;

    RETURN NEW;
END;
$function$;

DROP TABLE public.auth_account_settings_grants;

COMMIT;
