-- ============================================================
-- FIXBACK AUTH
-- Migration 000014
-- Account Recovery Grants
-- ============================================================

BEGIN;

-- ------------------------------------------------------------
-- 0. PREFLIGHT
-- ------------------------------------------------------------

DO $$
BEGIN
    IF TO_REGCLASS('public.users') IS NULL THEN
        RAISE EXCEPTION 'Missing prerequisite table: public.users';
    END IF;

    IF TO_REGCLASS('public.auth_email_otp_challenges') IS NULL THEN
        RAISE EXCEPTION
            'Missing prerequisite table: public.auth_email_otp_challenges';
    END IF;

    IF TO_REGCLASS('public.auth_registration_grants') IS NULL THEN
        RAISE EXCEPTION
            'Missing prerequisite table: public.auth_registration_grants';
    END IF;

    IF TO_REGCLASS('public.auth_account_recovery_grants') IS NOT NULL THEN
        RAISE EXCEPTION
            'Table public.auth_account_recovery_grants already exists';
    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM information_schema.columns
        WHERE table_schema = 'public'
          AND table_name = 'users'
          AND column_name = 'email'
    ) OR NOT EXISTS (
        SELECT 1
        FROM information_schema.columns
        WHERE table_schema = 'public'
          AND table_name = 'users'
          AND column_name = 'email_verified_at'
    ) OR NOT EXISTS (
        SELECT 1
        FROM information_schema.columns
        WHERE table_schema = 'public'
          AND table_name = 'users'
          AND column_name = 'username'
    ) OR NOT EXISTS (
        SELECT 1
        FROM information_schema.columns
        WHERE table_schema = 'public'
          AND table_name = 'users'
          AND column_name = 'password_hash'
    ) OR NOT EXISTS (
        SELECT 1
        FROM information_schema.columns
        WHERE table_schema = 'public'
          AND table_name = 'users'
          AND column_name = 'status'
    ) OR NOT EXISTS (
        SELECT 1
        FROM information_schema.columns
        WHERE table_schema = 'public'
          AND table_name = 'users'
          AND column_name = 'deleted_at'
    ) THEN
        RAISE EXCEPTION
            'Missing required users columns';
    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM information_schema.columns
        WHERE table_schema = 'public'
          AND table_name = 'auth_email_otp_challenges'
          AND column_name = 'purpose'
    ) OR NOT EXISTS (
        SELECT 1
        FROM information_schema.columns
        WHERE table_schema = 'public'
          AND table_name = 'auth_email_otp_challenges'
          AND column_name = 'user_id'
    ) OR NOT EXISTS (
        SELECT 1
        FROM information_schema.columns
        WHERE table_schema = 'public'
          AND table_name = 'auth_email_otp_challenges'
          AND column_name = 'verified_at'
    ) OR NOT EXISTS (
        SELECT 1
        FROM information_schema.columns
        WHERE table_schema = 'public'
          AND table_name = 'auth_email_otp_challenges'
          AND column_name = 'consumed_at'
    ) THEN
        RAISE EXCEPTION
            'Missing required OTP challenge columns';
    END IF;
END;
$$;

-- ------------------------------------------------------------
-- 1. ACCOUNT RECOVERY GRANTS TABLE
-- ------------------------------------------------------------


CREATE TABLE public.auth_account_recovery_grants (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    challenge_id UUID NOT NULL,
    user_id UUID NOT NULL,

    email TEXT NOT NULL,

-- HMAC-SHA256 digest.
-- NULL after the grant reaches a terminal state.
grant_digest BYTEA NULL,

    status VARCHAR(16) NOT NULL DEFAULT 'ACTIVE',

    issued_at TIMESTAMPTZ NOT NULL DEFAULT clock_timestamp(),
    expires_at TIMESTAMPTZ NOT NULL,

    consumed_at TIMESTAMPTZ NULL,
    consumed_user_id UUID NULL,

    expired_at TIMESTAMPTZ NULL,
    revoked_at TIMESTAMPTZ NULL,

    updated_at TIMESTAMPTZ NOT NULL DEFAULT clock_timestamp(),

    CONSTRAINT auth_account_recovery_grants_challenge_fk
        FOREIGN KEY (challenge_id)
        REFERENCES public.auth_email_otp_challenges(id)
        ON DELETE RESTRICT,

    CONSTRAINT auth_account_recovery_grants_user_fk
        FOREIGN KEY (user_id)
        REFERENCES public.users(id)
        ON DELETE RESTRICT,

    CONSTRAINT auth_account_recovery_grants_consumed_user_fk
        FOREIGN KEY (consumed_user_id)
        REFERENCES public.users(id)
        ON DELETE RESTRICT,

    CONSTRAINT auth_account_recovery_grants_email_chk
        CHECK (
            email <> ''
            AND email = BTRIM(email)
            AND CHAR_LENGTH(email) <= 254
            AND email = LOWER(email COLLATE "C")
        ),

    CONSTRAINT auth_account_recovery_grants_digest_chk
        CHECK (
            grant_digest IS NULL
            OR OCTET_LENGTH(grant_digest) = 32
        ),

    CONSTRAINT auth_account_recovery_grants_status_chk
        CHECK (
            status IN (
                'ACTIVE',
                'CONSUMED',
                'EXPIRED',
                'REVOKED'
            )
        ),

    CONSTRAINT auth_account_recovery_grants_time_chk
        CHECK (expires_at > issued_at),

    CONSTRAINT auth_account_recovery_grants_state_chk
        CHECK (
            (
                status = 'ACTIVE'
                AND grant_digest IS NOT NULL
                AND consumed_at IS NULL
                AND consumed_user_id IS NULL
                AND expired_at IS NULL
                AND revoked_at IS NULL
            )
            OR
            (
                status = 'CONSUMED'
                AND grant_digest IS NULL
                AND consumed_at IS NOT NULL
                AND consumed_user_id = user_id
                AND expired_at IS NULL
                AND revoked_at IS NULL
            )
            OR
            (
                status = 'EXPIRED'
                AND grant_digest IS NULL
                AND consumed_at IS NULL
                AND consumed_user_id IS NULL
                AND expired_at IS NOT NULL
                AND revoked_at IS NULL
            )
            OR
            (
                status = 'REVOKED'
                AND grant_digest IS NULL
                AND consumed_at IS NULL
                AND consumed_user_id IS NULL
                AND expired_at IS NULL
                AND revoked_at IS NOT NULL
            )
        )
);

-- ------------------------------------------------------------
-- 2. INDEXES
-- ------------------------------------------------------------

-- Satu OTP challenge hanya dapat menerbitkan satu recovery grant.
CREATE UNIQUE INDEX auth_account_recovery_grants_challenge_uq ON public.auth_account_recovery_grants (challenge_id);

-- Satu akun hanya boleh memiliki satu grant ACTIVE.
CREATE UNIQUE INDEX auth_account_recovery_grants_active_user_uq ON public.auth_account_recovery_grants (user_id)
WHERE
    status = 'ACTIVE';

-- Digest tidak boleh digunakan oleh grant lain.
-- Digest terminal bernilai NULL sehingga tidak ikut indeks.
CREATE UNIQUE INDEX auth_account_recovery_grants_digest_uq ON public.auth_account_recovery_grants (grant_digest)
WHERE
    grant_digest IS NOT NULL;

-- Mendukung pencarian grant yang perlu kedaluwarsa.
CREATE INDEX auth_account_recovery_grants_expiry_idx ON public.auth_account_recovery_grants (expires_at)
WHERE
    status = 'ACTIVE';

-- Riwayat grant berdasarkan akun.
CREATE INDEX auth_account_recovery_grants_user_history_idx ON public.auth_account_recovery_grants (user_id, issued_at DESC);

-- ------------------------------------------------------------
-- 3. SOURCE VALIDATION
-- ------------------------------------------------------------

CREATE FUNCTION public.auth_account_recovery_grants_source_guard_fn()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $function$
DECLARE
    v_challenge RECORD;
    v_user RECORD;
BEGIN
    IF NEW.status <> 'ACTIVE' THEN
        RAISE EXCEPTION
            'New account recovery grant must start ACTIVE'
            USING ERRCODE = '23514';
    END IF;

    IF NEW.grant_digest IS NULL
       OR OCTET_LENGTH(NEW.grant_digest) <> 32 THEN
        RAISE EXCEPTION
            'Account recovery grant requires a 32-byte digest'
            USING ERRCODE = '23514';
    END IF;

    IF NEW.expires_at <= clock_timestamp() THEN
        RAISE EXCEPTION
            'Cannot issue an already expired account recovery grant'
            USING ERRCODE = '23514';
    END IF;

    IF NEW.issued_at > clock_timestamp() THEN
        RAISE EXCEPTION
            'Grant issued_at cannot be in the future'
            USING ERRCODE = '23514';
    END IF;


    -- Lock the OTP challenge while validating its identity.
    SELECT
        purpose,
        email,
        user_id,
        status,
        verified_at,
        consumed_at,
        expires_at
    INTO v_challenge
    FROM public.auth_email_otp_challenges
    WHERE id = NEW.challenge_id
    FOR SHARE;

    IF NOT FOUND THEN
        RAISE EXCEPTION
            'Account recovery grant references an unknown OTP challenge'
            USING ERRCODE = '23503';
    END IF;

    IF v_challenge.purpose IS DISTINCT FROM 'ACCOUNT_RECOVERY' THEN
        RAISE EXCEPTION
            'Recovery grant requires ACCOUNT_RECOVERY OTP purpose'
            USING ERRCODE = '23514';
    END IF;

    IF v_challenge.status IS DISTINCT FROM 'CONSUMED'
       OR v_challenge.verified_at IS NULL
       OR v_challenge.consumed_at IS NULL THEN
        RAISE EXCEPTION
            'Recovery grant requires a consumed and verified OTP challenge'
            USING ERRCODE = '23514';
    END IF;

    IF v_challenge.verified_at > v_challenge.expires_at THEN
        RAISE EXCEPTION
            'OTP challenge was verified after its expiration'
            USING ERRCODE = '23514';
    END IF;

    IF v_challenge.user_id IS DISTINCT FROM NEW.user_id
       OR v_challenge.email IS DISTINCT FROM NEW.email THEN
        RAISE EXCEPTION
            'Recovery grant identity does not match its OTP challenge'
            USING ERRCODE = '23514';
    END IF;


    -- Lock the account while validating its current identity.
    SELECT
        id,
        email,
        email_verified_at,
        status,
        deleted_at
    INTO v_user
    FROM public.users
    WHERE id = NEW.user_id
    FOR SHARE;

    IF NOT FOUND THEN
        RAISE EXCEPTION
            'Account recovery grant references an unknown user'
            USING ERRCODE = '23503';
    END IF;

    IF v_user.status IS DISTINCT FROM 'ACTIVE'
       OR v_user.deleted_at IS NOT NULL THEN
        RAISE EXCEPTION
            'Recovery grant requires an active account'
            USING ERRCODE = '23514';
    END IF;

    IF v_user.email IS NULL
       OR v_user.email_verified_at IS NULL
       OR v_user.email IS DISTINCT FROM NEW.email THEN
        RAISE EXCEPTION
            'Recovery grant email does not match a verified account email'
            USING ERRCODE = '23514';
    END IF;

    RETURN NEW;
END;
$function$;

CREATE TRIGGER auth_account_recovery_grants_source_guard
BEFORE INSERT
ON public.auth_account_recovery_grants
FOR EACH ROW
EXECUTE FUNCTION public.auth_account_recovery_grants_source_guard_fn();

-- ------------------------------------------------------------
-- 4. GRANT STATE VALIDATION
-- ------------------------------------------------------------

CREATE FUNCTION public.auth_account_recovery_grants_state_guard_fn()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $function$
BEGIN
    -- No terminal grant can be modified or reopened.
    IF OLD.status <> 'ACTIVE' THEN
        RAISE EXCEPTION
            'Terminal account recovery grants are immutable'
            USING ERRCODE = '23514';
    END IF;


    -- Grant identity and lifetime cannot be altered.
    IF NEW.id IS DISTINCT FROM OLD.id
       OR NEW.challenge_id IS DISTINCT FROM OLD.challenge_id
       OR NEW.user_id IS DISTINCT FROM OLD.user_id
       OR NEW.email IS DISTINCT FROM OLD.email
       OR NEW.issued_at IS DISTINCT FROM OLD.issued_at
       OR NEW.expires_at IS DISTINCT FROM OLD.expires_at THEN
        RAISE EXCEPTION
            'Account recovery grant identity and lifetime are immutable'
            USING ERRCODE = '23514';
    END IF;


    IF NEW.status NOT IN (
        'CONSUMED',
        'EXPIRED',
        'REVOKED'
    ) THEN
        RAISE EXCEPTION
            'ACTIVE recovery grant must transition to a terminal state'
            USING ERRCODE = '23514';
    END IF;


    -- Every terminal state must erase the digest.
    IF NEW.grant_digest IS NOT NULL THEN
        RAISE EXCEPTION
            'Terminal account recovery grant must clear grant_digest'
            USING ERRCODE = '23514';
    END IF;


    IF NEW.status = 'CONSUMED' THEN
        IF NEW.consumed_at IS NULL
           OR NEW.consumed_user_id IS DISTINCT FROM OLD.user_id
           OR NEW.expired_at IS NOT NULL
           OR NEW.revoked_at IS NOT NULL THEN
            RAISE EXCEPTION
                'Invalid CONSUMED account recovery grant state'
                USING ERRCODE = '23514';
        END IF;

        IF NEW.consumed_at < OLD.issued_at
           OR NEW.consumed_at > OLD.expires_at
           OR NEW.consumed_at > clock_timestamp() THEN
            RAISE EXCEPTION
                'Recovery grant consumption timestamp is invalid'
                USING ERRCODE = '23514';
        END IF;

        RETURN NEW;
    END IF;


    IF NEW.status = 'EXPIRED' THEN
        IF NEW.expired_at IS NULL
           OR NEW.consumed_at IS NOT NULL
           OR NEW.consumed_user_id IS NOT NULL
           OR NEW.revoked_at IS NOT NULL THEN
            RAISE EXCEPTION
                'Invalid EXPIRED account recovery grant state'
                USING ERRCODE = '23514';
        END IF;

        IF clock_timestamp() < OLD.expires_at
           OR NEW.expired_at < OLD.expires_at THEN
            RAISE EXCEPTION
                'Account recovery grant cannot expire before expires_at'
                USING ERRCODE = '23514';
        END IF;

        RETURN NEW;
    END IF;


    IF NEW.status = 'REVOKED' THEN
        IF NEW.revoked_at IS NULL
           OR NEW.consumed_at IS NOT NULL
           OR NEW.consumed_user_id IS NOT NULL
           OR NEW.expired_at IS NOT NULL THEN
            RAISE EXCEPTION
                'Invalid REVOKED account recovery grant state'
                USING ERRCODE = '23514';
        END IF;

        IF NEW.revoked_at < OLD.issued_at
           OR NEW.revoked_at > clock_timestamp() THEN
            RAISE EXCEPTION
                'Recovery grant revocation timestamp is invalid'
                USING ERRCODE = '23514';
        END IF;

        RETURN NEW;
    END IF;

    RETURN NEW;
END;
$function$;

CREATE TRIGGER auth_account_recovery_grants_state_guard
BEFORE UPDATE
ON public.auth_account_recovery_grants
FOR EACH ROW
EXECUTE FUNCTION public.auth_account_recovery_grants_state_guard_fn();

-- ------------------------------------------------------------
-- 5. AUTOMATIC GRANT CONSUMPTION ON CREDENTIAL UPDATE
-- ------------------------------------------------------------

CREATE FUNCTION public.users_consume_account_recovery_grant_on_credential_update_fn()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $function$
DECLARE
    v_grant_id UUID;
BEGIN
    -- This trigger only executes for actual credential changes.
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


    -- Consume exactly one active, unexpired grant belonging
    -- to this account.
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

CREATE TRIGGER users_consume_account_recovery_grant_on_credential_update
AFTER UPDATE OF username, password_hash
ON public.users
FOR EACH ROW
WHEN (
    OLD.username IS DISTINCT FROM NEW.username
    OR OLD.password_hash IS DISTINCT FROM NEW.password_hash
)
EXECUTE FUNCTION
    public.users_consume_account_recovery_grant_on_credential_update_fn();

-- ------------------------------------------------------------
-- 6. COMMENTS
-- ------------------------------------------------------------

COMMENT ON TABLE public.auth_account_recovery_grants IS 'One-time grants issued after a verified ACCOUNT_RECOVERY OTP challenge.';

COMMENT ON COLUMN public.auth_account_recovery_grants.challenge_id IS 'Consumed ACCOUNT_RECOVERY OTP challenge that authorized this grant.';

COMMENT ON COLUMN public.auth_account_recovery_grants.user_id IS 'Existing active account that owns this recovery grant.';

COMMENT ON COLUMN public.auth_account_recovery_grants.email IS 'Canonical verified email bound to the recovery challenge and account.';

COMMENT ON COLUMN public.auth_account_recovery_grants.grant_digest IS 'HMAC-SHA256 digest of the opaque recovery grant. Cleared when consumed, expired or revoked.';

COMMENT ON COLUMN public.auth_account_recovery_grants.consumed_user_id IS 'Account whose credential update consumed this recovery grant. Must match user_id.';

COMMIT;