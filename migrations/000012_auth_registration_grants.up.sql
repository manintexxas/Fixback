BEGIN;

-- ============================================================
-- MIGRATION 000012: AUTH REGISTRATION GRANTS
--
-- Purpose:
--   1. Persist verified Registration grants.
--   2. Bind each grant to one consumed Registration OTP.
--   3. Store HMAC-SHA-256 digest only.
--   4. Enforce expiration and single-use lifecycle.
--   5. Require a valid active grant when creating a new
--      account with an email identity.
--   6. Consume the grant automatically after account creation.
--
-- Requirements:
--   Migration 000010: Email Identity
--   Migration 000011: OTP Challenge
--
-- Grant expiry duration is configured by the backend.
-- It is intentionally not hardcoded in this migration.
-- ============================================================

-- ============================================================
-- 1. PRE-FLIGHT VALIDATION
-- ============================================================

DO $$
BEGIN

    IF TO_REGCLASS('public.users') IS NULL THEN
        RAISE EXCEPTION
            'Migration 000012: public.users does not exist';
    END IF;

    IF TO_REGCLASS('public.auth_email_otp_challenges') IS NULL THEN
        RAISE EXCEPTION
            'Migration 000012: OTP challenge table is required';
    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM information_schema.columns
        WHERE table_schema = 'public'
          AND table_name = 'users'
          AND column_name = 'email'
          AND data_type = 'text'
    ) OR NOT EXISTS (
        SELECT 1
        FROM information_schema.columns
        WHERE table_schema = 'public'
          AND table_name = 'users'
          AND column_name = 'email_verified_at'
          AND data_type = 'timestamp with time zone'
    ) THEN
        RAISE EXCEPTION
            'Migration 000012: verified email identity columns are required';
    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM pg_constraint
        WHERE conrelid = 'public.users'::regclass
          AND conname = 'users_email_lowercase_chk'
          AND contype = 'c'
          AND convalidated
    ) THEN
        RAISE EXCEPTION
            'Migration 000012: validated lowercase email constraint is required';
    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM pg_constraint
        WHERE conrelid =
            'public.auth_email_otp_challenges'::regclass
          AND conname = 'auth_email_otp_digest_state_chk'
          AND contype = 'c'
          AND convalidated
    ) THEN
        RAISE EXCEPTION
            'Migration 000012: OTP challenge lifecycle constraint is required';
    END IF;

    IF TO_REGCLASS('public.auth_registration_grants') IS NOT NULL THEN
        RAISE EXCEPTION
            'Migration 000012: auth_registration_grants already exists; inspect database before continuing';
    END IF;

END $$;

-- ============================================================
-- 2. REGISTRATION GRANT TABLE
-- ============================================================


CREATE TABLE public.auth_registration_grants (

    id UUID PRIMARY KEY,

-- One Registration OTP challenge can issue only one grant.
challenge_id UUID NOT NULL,

-- Canonical lowercase verified email.
email TEXT NOT NULL,

-- HMAC-SHA-256 digest of the opaque Registration Grant.
-- Raw grant tokens must never be persisted.
grant_digest BYTEA NOT NULL,
status VARCHAR(16) NOT NULL DEFAULT 'ACTIVE',
issued_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
expires_at TIMESTAMPTZ NOT NULL,

-- Set when account creation successfully consumes the grant.
consumed_at TIMESTAMPTZ NULL,

-- Account created using this grant.
consumed_user_id UUID NULL,

-- Set when an active grant is explicitly expired.
expired_at TIMESTAMPTZ NULL,

-- Set when an active grant is explicitly revoked.
revoked_at TIMESTAMPTZ NULL,
updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

-- --------------------------------------------------------
-- Source OTP challenge
-- --------------------------------------------------------

CONSTRAINT auth_registration_grants_challenge_fk FOREIGN KEY (challenge_id) REFERENCES public.auth_email_otp_challenges (id) ON DELETE RESTRICT,

-- --------------------------------------------------------
-- Consumed account
-- --------------------------------------------------------

CONSTRAINT auth_registration_grants_consumed_user_fk FOREIGN KEY (consumed_user_id) REFERENCES public.users (id) ON DELETE RESTRICT,

-- --------------------------------------------------------
-- One grant per OTP challenge.
-- --------------------------------------------------------

CONSTRAINT auth_registration_grants_challenge_uq UNIQUE (challenge_id),

-- --------------------------------------------------------
-- One grant can create only one account.
-- NULL values are allowed for unconsumed grants.
-- --------------------------------------------------------

CONSTRAINT auth_registration_grants_consumed_user_uq UNIQUE (consumed_user_id),

-- --------------------------------------------------------
-- Canonical email
-- --------------------------------------------------------

CONSTRAINT auth_registration_grants_email_chk CHECK (
    email <> ''
    AND email = BTRIM(email)
    AND CHAR_LENGTH(email) <= 254
    AND email COLLATE "C" = LOWER(email COLLATE "C")
),

-- --------------------------------------------------------
-- HMAC digest length
-- --------------------------------------------------------

CONSTRAINT auth_registration_grants_digest_chk CHECK (
    grant_digest IS NULL
    OR OCTET_LENGTH(grant_digest) = 32
),

-- --------------------------------------------------------
-- Grant status
-- --------------------------------------------------------

CONSTRAINT auth_registration_grants_status_chk CHECK (
    status IN (
        'ACTIVE',
        'CONSUMED',
        'EXPIRED',
        'REVOKED'
    )
),

-- --------------------------------------------------------
-- Grant expiry
-- --------------------------------------------------------

CONSTRAINT auth_registration_grants_expiry_chk CHECK (expires_at > issued_at),

-- --------------------------------------------------------
-- Grant lifecycle consistency
-- --------------------------------------------------------

CONSTRAINT auth_registration_grants_state_chk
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
                AND consumed_user_id IS NOT NULL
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

-- ============================================================
-- 3. ACTIVE EMAIL UNIQUENESS
-- ============================================================

-- An email can have at most one active Registration Grant.
--
-- Expired grants must be transitioned to EXPIRED before
-- a new grant can be issued for the same email.

CREATE UNIQUE INDEX auth_registration_grants_active_email_uq ON public.auth_registration_grants (email COLLATE "C")
WHERE
    status = 'ACTIVE';

-- ============================================================
-- 4. GRANT DIGEST LOOKUP
-- ============================================================

-- Supports secure lookup by HMAC digest.
-- Consumed, expired and revoked grants have no digest.

CREATE UNIQUE INDEX auth_registration_grants_digest_uq ON public.auth_registration_grants (grant_digest)
WHERE
    grant_digest IS NOT NULL;

-- ============================================================
-- 5. ACTIVE GRANT EXPIRY
-- ============================================================

CREATE INDEX auth_registration_grants_active_expiry_idx ON public.auth_registration_grants (expires_at)
WHERE
    status = 'ACTIVE';

-- ============================================================
-- 6. VALIDATE REGISTRATION OTP SOURCE
-- ============================================================

CREATE FUNCTION public.validate_auth_registration_grant_source()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path = pg_catalog, public
AS $function$
DECLARE
    v_purpose VARCHAR(24);
    v_email TEXT;
    v_user_id UUID;
    v_status VARCHAR(16);
    v_verified_at TIMESTAMPTZ;
    v_consumed_at TIMESTAMPTZ;
BEGIN

    SELECT
        purpose,
        email,
        user_id,
        status,
        verified_at,
        consumed_at

    INTO
        v_purpose,
        v_email,
        v_user_id,
        v_status,
        v_verified_at,
        v_consumed_at

    FROM public.auth_email_otp_challenges

    WHERE id = NEW.challenge_id

    FOR SHARE;


    IF NOT FOUND THEN
        RAISE EXCEPTION USING
            ERRCODE = '23514',
            CONSTRAINT = 'auth_registration_grant_source_chk',
            MESSAGE = 'Registration grant source challenge does not exist';
    END IF;


    IF v_purpose <> 'REGISTRATION'
       OR v_user_id IS NOT NULL
       OR v_email IS DISTINCT FROM NEW.email
       OR v_status <> 'CONSUMED'
       OR v_verified_at IS NULL
       OR v_consumed_at IS NULL
    THEN
        RAISE EXCEPTION USING
            ERRCODE = '23514',
            CONSTRAINT = 'auth_registration_grant_source_chk',
            MESSAGE = 'Registration grant requires a consumed, verified Registration OTP challenge with matching email';
    END IF;


    IF NEW.expires_at <= clock_timestamp() THEN
        RAISE EXCEPTION USING
            ERRCODE = '23514',
            CONSTRAINT = 'auth_registration_grant_expiry_chk',
            MESSAGE = 'Registration grant must have a future expiry';
    END IF;


    -- Do not issue a Registration Grant for an email already
    -- linked to a non-soft-deleted account.

    IF EXISTS (
        SELECT 1
        FROM public.users u
        WHERE u.email = NEW.email
          AND u.deleted_at IS NULL
    ) THEN
        RAISE EXCEPTION USING
            ERRCODE = '23514',
            CONSTRAINT = 'auth_registration_grant_email_available_chk',
            MESSAGE = 'Registration email already belongs to an active account';
    END IF;


    RETURN NEW;

END;
$function$;

CREATE TRIGGER auth_registration_grant_source_guard
BEFORE INSERT
ON public.auth_registration_grants
FOR EACH ROW
EXECUTE FUNCTION public.validate_auth_registration_grant_source();

-- ============================================================
-- 7. ENFORCE GRANT STATE TRANSITIONS
-- ============================================================

CREATE FUNCTION public.enforce_auth_registration_grant_state()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path = pg_catalog, public
AS $function$
DECLARE
    v_user_email TEXT;
    v_user_verified_at TIMESTAMPTZ;
    v_user_deleted_at TIMESTAMPTZ;
BEGIN

    -- --------------------------------------------------------
    -- Immutable grant identity.
    -- --------------------------------------------------------

    IF NEW.id IS DISTINCT FROM OLD.id
       OR NEW.challenge_id IS DISTINCT FROM OLD.challenge_id
       OR NEW.email IS DISTINCT FROM OLD.email
       OR NEW.issued_at IS DISTINCT FROM OLD.issued_at
       OR NEW.expires_at IS DISTINCT FROM OLD.expires_at
    THEN
        RAISE EXCEPTION USING
            ERRCODE = '23514',
            CONSTRAINT = 'auth_registration_grant_identity_immutable_chk',
            MESSAGE = 'Registration grant identity and expiry are immutable';
    END IF;


    -- --------------------------------------------------------
    -- Same-state updates may only update operational metadata.
    -- Grant digest and lifecycle timestamps are immutable.
    -- --------------------------------------------------------

    IF NEW.status = OLD.status THEN

        IF NEW.grant_digest IS DISTINCT FROM OLD.grant_digest
           OR NEW.consumed_at IS DISTINCT FROM OLD.consumed_at
           OR NEW.consumed_user_id IS DISTINCT FROM OLD.consumed_user_id
           OR NEW.expired_at IS DISTINCT FROM OLD.expired_at
           OR NEW.revoked_at IS DISTINCT FROM OLD.revoked_at
        THEN
            RAISE EXCEPTION USING
                ERRCODE = '23514',
                CONSTRAINT = 'auth_registration_grant_state_immutable_chk',
                MESSAGE = 'Registration grant lifecycle data cannot change without a valid state transition';
        END IF;

        RETURN NEW;

    END IF;


    -- --------------------------------------------------------
    -- Only ACTIVE grants may transition.
    -- Terminal states can never be reopened.
    -- --------------------------------------------------------

    IF OLD.status <> 'ACTIVE' THEN
        RAISE EXCEPTION USING
            ERRCODE = '23514',
            CONSTRAINT = 'auth_registration_grant_terminal_state_chk',
            MESSAGE = 'Consumed, expired or revoked Registration Grants cannot be reopened';
    END IF;


    -- --------------------------------------------------------
    -- ACTIVE -> CONSUMED
    -- --------------------------------------------------------

    IF NEW.status = 'CONSUMED' THEN

        IF NEW.grant_digest IS NOT NULL
           OR NEW.consumed_at IS NULL
           OR NEW.consumed_user_id IS NULL
           OR NEW.expired_at IS NOT NULL
           OR NEW.revoked_at IS NOT NULL
        THEN
            RAISE EXCEPTION USING
                ERRCODE = '23514',
                CONSTRAINT = 'auth_registration_grant_consumption_chk',
                MESSAGE = 'Consumed Registration Grant has invalid lifecycle data';
        END IF;


        SELECT
            email,
            email_verified_at,
            deleted_at

        INTO
            v_user_email,
            v_user_verified_at,
            v_user_deleted_at

        FROM public.users

        WHERE id = NEW.consumed_user_id

        FOR SHARE;


        IF NOT FOUND
           OR v_user_email IS DISTINCT FROM OLD.email
           OR v_user_verified_at IS NULL
           OR v_user_deleted_at IS NOT NULL
        THEN
            RAISE EXCEPTION USING
                ERRCODE = '23514',
                CONSTRAINT = 'auth_registration_grant_consumed_user_chk',
                MESSAGE = 'Registration Grant must be consumed by the active account with the matching verified email';
        END IF;

        RETURN NEW;

    END IF;


    -- --------------------------------------------------------
    -- ACTIVE -> EXPIRED
    -- --------------------------------------------------------

    IF NEW.status = 'EXPIRED' THEN

        IF OLD.expires_at > clock_timestamp() THEN
            RAISE EXCEPTION USING
                ERRCODE = '23514',
                CONSTRAINT = 'auth_registration_grant_expired_chk',
                MESSAGE = 'Registration Grant cannot be expired before its expiry time';
        END IF;

        IF NEW.grant_digest IS NOT NULL
           OR NEW.consumed_at IS NOT NULL
           OR NEW.consumed_user_id IS NOT NULL
           OR NEW.expired_at IS NULL
           OR NEW.revoked_at IS NOT NULL
        THEN
            RAISE EXCEPTION USING
                ERRCODE = '23514',
                CONSTRAINT = 'auth_registration_grant_expired_state_chk',
                MESSAGE = 'Expired Registration Grant has invalid lifecycle data';
        END IF;

        RETURN NEW;

    END IF;


    -- --------------------------------------------------------
    -- ACTIVE -> REVOKED
    -- --------------------------------------------------------

    IF NEW.status = 'REVOKED' THEN

        IF NEW.grant_digest IS NOT NULL
           OR NEW.consumed_at IS NOT NULL
           OR NEW.consumed_user_id IS NOT NULL
           OR NEW.expired_at IS NOT NULL
           OR NEW.revoked_at IS NULL
        THEN
            RAISE EXCEPTION USING
                ERRCODE = '23514',
                CONSTRAINT = 'auth_registration_grant_revoked_state_chk',
                MESSAGE = 'Revoked Registration Grant has invalid lifecycle data';
        END IF;

        RETURN NEW;

    END IF;


    RAISE EXCEPTION USING
        ERRCODE = '23514',
        CONSTRAINT = 'auth_registration_grant_state_transition_chk',
        MESSAGE = 'Invalid Registration Grant state transition';

END;
$function$;

CREATE TRIGGER auth_registration_grant_state_guard
BEFORE UPDATE
ON public.auth_registration_grants
FOR EACH ROW
EXECUTE FUNCTION public.enforce_auth_registration_grant_state();

-- ============================================================
-- 8. REQUIRE GRANT WHEN CREATING A NEW ACCOUNT
-- ============================================================

-- Every new user must have:
--   - A canonical email.
--   - A verification timestamp.
--   - An active, unexpired Registration Grant.
--
-- Existing users are not affected by this INSERT trigger.
-- Existing legacy accounts may continue to have email = NULL.

CREATE FUNCTION public.consume_registration_grant_on_user_insert()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path = pg_catalog, public
AS $function$
DECLARE
    v_grant_id UUID;
BEGIN

    IF NEW.email IS NULL
       OR NEW.email_verified_at IS NULL
    THEN
        RAISE EXCEPTION USING
            ERRCODE = '23514',
            CONSTRAINT = 'users_registration_grant_required_chk',
            MESSAGE = 'New accounts require a verified email and a valid Registration Grant';
    END IF;


    -- Lock the active grant.
    -- The unique partial index guarantees at most one active
    -- Registration Grant for this email.

    SELECT id

    INTO v_grant_id

    FROM public.auth_registration_grants

    WHERE email = NEW.email
      AND status = 'ACTIVE'
      AND expires_at > clock_timestamp()

    FOR UPDATE;


    IF NOT FOUND THEN
        RAISE EXCEPTION USING
            ERRCODE = '23514',
            CONSTRAINT = 'users_registration_grant_required_chk',
            MESSAGE = 'A valid active Registration Grant is required to create this account';
    END IF;


    -- Consume the grant in the same transaction as account
    -- creation. Any failure rolls back both operations.

    UPDATE public.auth_registration_grants

    SET
        status = 'CONSUMED',
        grant_digest = NULL,
        consumed_at = clock_timestamp(),
        consumed_user_id = NEW.id,
        updated_at = clock_timestamp()

    WHERE id = v_grant_id
      AND status = 'ACTIVE';


    IF NOT FOUND THEN
        RAISE EXCEPTION USING
            ERRCODE = '23514',
            CONSTRAINT = 'users_registration_grant_consume_chk',
            MESSAGE = 'Registration Grant could not be consumed';
    END IF;


    RETURN NEW;

END;
$function$;

CREATE TRIGGER users_registration_grant_consumer
AFTER INSERT
ON public.users
FOR EACH ROW
EXECUTE FUNCTION public.consume_registration_grant_on_user_insert();

-- ============================================================
-- 9. EMAIL IDENTITY IMMUTABILITY
-- ============================================================

-- Current Auth scope does not include email change.
-- A future email change feature must have its own verification
-- and grant workflow.

CREATE FUNCTION public.protect_users_email_identity()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path = pg_catalog, public
AS $function$
BEGIN

    IF NEW.email IS DISTINCT FROM OLD.email
       OR NEW.email_verified_at IS DISTINCT FROM OLD.email_verified_at
    THEN
        RAISE EXCEPTION USING
            ERRCODE = '23514',
            CONSTRAINT = 'users_email_identity_immutable_chk',
            MESSAGE = 'Email identity cannot be changed without a dedicated email verification workflow';
    END IF;

    RETURN NEW;

END;
$function$;

CREATE TRIGGER users_email_identity_immutable
BEFORE UPDATE OF email, email_verified_at
ON public.users
FOR EACH ROW
EXECUTE FUNCTION public.protect_users_email_identity();

-- ============================================================
-- 10. DOCUMENTATION
-- ============================================================

COMMENT ON TABLE public.auth_registration_grants IS 'Single-use server-issued Registration Grants bound to consumed Registration OTP challenges. Only HMAC-SHA-256 digests are stored.';

COMMENT ON COLUMN public.auth_registration_grants.challenge_id IS 'Unique source Registration OTP challenge. The challenge must be verified and consumed before grant issuance.';

COMMENT ON COLUMN public.auth_registration_grants.email IS 'Canonical lowercase email verified by the source Registration OTP challenge.';

COMMENT ON COLUMN public.auth_registration_grants.grant_digest IS '32-byte HMAC-SHA-256 digest of the opaque Registration Grant. Raw grant tokens must never be stored.';

COMMENT ON COLUMN public.auth_registration_grants.expires_at IS 'Backend-defined expiration timestamp. Expiry duration is configuration, not a database constant.';

COMMENT ON COLUMN public.auth_registration_grants.consumed_user_id IS 'The account created using this Registration Grant. Set atomically when the account is inserted.';

COMMENT ON COLUMN public.auth_registration_grants.expired_at IS 'Timestamp when an active expired grant was transitioned to EXPIRED.';

COMMENT ON COLUMN public.auth_registration_grants.revoked_at IS 'Timestamp when an active grant was explicitly revoked.';

-- ============================================================
-- 11. FINAL VALIDATION
-- ============================================================

DO $$
DECLARE
    v_table_exists BOOLEAN;

    v_active_index BOOLEAN;
    v_digest_index BOOLEAN;
    v_expiry_index BOOLEAN;

    v_source_trigger BOOLEAN;
    v_state_trigger BOOLEAN;
    v_consumer_trigger BOOLEAN;
    v_email_immutable_trigger BOOLEAN;

    v_source_function BOOLEAN;
    v_state_function BOOLEAN;
    v_consumer_function BOOLEAN;
    v_email_immutable_function BOOLEAN;

BEGIN

    v_table_exists :=
        TO_REGCLASS('public.auth_registration_grants') IS NOT NULL;

    IF NOT v_table_exists THEN
        RAISE EXCEPTION
            'Migration 000012: registration grant table validation failed';
    END IF;


    SELECT EXISTS (
        SELECT 1
        FROM pg_index i
        JOIN pg_class idx ON idx.oid = i.indexrelid
        WHERE i.indrelid =
            'public.auth_registration_grants'::regclass
          AND idx.relname = 'auth_registration_grants_active_email_uq'
          AND i.indisunique
          AND i.indisvalid
          AND i.indisready
    )
    INTO v_active_index;


    SELECT EXISTS (
        SELECT 1
        FROM pg_index i
        JOIN pg_class idx ON idx.oid = i.indexrelid
        WHERE i.indrelid =
            'public.auth_registration_grants'::regclass
          AND idx.relname = 'auth_registration_grants_digest_uq'
          AND i.indisunique
          AND i.indisvalid
          AND i.indisready
    )
    INTO v_digest_index;


    SELECT EXISTS (
        SELECT 1
        FROM pg_index i
        JOIN pg_class idx ON idx.oid = i.indexrelid
        WHERE i.indrelid =
            'public.auth_registration_grants'::regclass
          AND idx.relname = 'auth_registration_grants_active_expiry_idx'
          AND i.indisvalid
          AND i.indisready
    )
    INTO v_expiry_index;


    SELECT EXISTS (
        SELECT 1
        FROM pg_trigger
        WHERE tgrelid =
            'public.auth_registration_grants'::regclass
          AND tgname = 'auth_registration_grant_source_guard'
          AND tgenabled = 'O'
          AND NOT tgisinternal
    )
    INTO v_source_trigger;


    SELECT EXISTS (
        SELECT 1
        FROM pg_trigger
        WHERE tgrelid =
            'public.auth_registration_grants'::regclass
          AND tgname = 'auth_registration_grant_state_guard'
          AND tgenabled = 'O'
          AND NOT tgisinternal
    )
    INTO v_state_trigger;


    SELECT EXISTS (
        SELECT 1
        FROM pg_trigger
        WHERE tgrelid = 'public.users'::regclass
          AND tgname = 'users_registration_grant_consumer'
          AND tgenabled = 'O'
          AND NOT tgisinternal
    )
    INTO v_consumer_trigger;


    SELECT EXISTS (
        SELECT 1
        FROM pg_trigger
        WHERE tgrelid = 'public.users'::regclass
          AND tgname = 'users_email_identity_immutable'
          AND tgenabled = 'O'
          AND NOT tgisinternal
    )
    INTO v_email_immutable_trigger;


    v_source_function :=
        TO_REGPROCEDURE(
            'public.validate_auth_registration_grant_source()'
        ) IS NOT NULL;

    v_state_function :=
        TO_REGPROCEDURE(
            'public.enforce_auth_registration_grant_state()'
        ) IS NOT NULL;

    v_consumer_function :=
        TO_REGPROCEDURE(
            'public.consume_registration_grant_on_user_insert()'
        ) IS NOT NULL;

    v_email_immutable_function :=
        TO_REGPROCEDURE(
            'public.protect_users_email_identity()'
        ) IS NOT NULL;


    IF NOT v_active_index
       OR NOT v_digest_index
       OR NOT v_expiry_index
       OR NOT v_source_trigger
       OR NOT v_state_trigger
       OR NOT v_consumer_trigger
       OR NOT v_email_immutable_trigger
       OR NOT v_source_function
       OR NOT v_state_function
       OR NOT v_consumer_function
       OR NOT v_email_immutable_function
    THEN
        RAISE EXCEPTION
            'Migration 000012: registration grant final validation failed';
    END IF;

END $$;

COMMIT;