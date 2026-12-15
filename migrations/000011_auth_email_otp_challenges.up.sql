BEGIN;

-- ============================================================
-- MIGRATION 000011: AUTH EMAIL OTP CHALLENGES
--
-- Purpose:
--   Store Registration and Account Recovery OTP challenges.
--
-- Security:
--   - Store HMAC-SHA-256 digest only, never plaintext OTP.
--   - Bind challenge to purpose and canonical lowercase email.
--   - Recovery challenge is bound to a verified account.
--   - One active challenge per purpose and email.
--   - Resend preserves failed-attempt count.
--   - OTP generation and resend counters cannot regress.
--
-- Requirements:
--   - Migration 000009: Username Integrity
--   - Migration 000010: Email Identity
--
-- OTP expiry, attempt limits, resend cooldown and resend limits
-- are controlled by backend configuration, not hardcoded here.
-- ============================================================

-- ============================================================
-- 1. PRE-FLIGHT VALIDATION
-- ============================================================

DO $$
BEGIN
    IF TO_REGCLASS('public.users') IS NULL THEN
        RAISE EXCEPTION
            'Migration 000011: public.users does not exist';
    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM information_schema.columns
        WHERE table_schema = 'public'
          AND table_name = 'users'
          AND column_name = 'email'
          AND data_type = 'text'
    ) THEN
        RAISE EXCEPTION
            'Migration 000011: email identity migration is required';
    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM information_schema.columns
        WHERE table_schema = 'public'
          AND table_name = 'users'
          AND column_name = 'email_verified_at'
          AND data_type = 'timestamp with time zone'
    ) THEN
        RAISE EXCEPTION
            'Migration 000011: email verification column is required';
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
            'Migration 000011: validated email lowercase constraint is required';
    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM pg_index i
        JOIN pg_class idx
            ON idx.oid = i.indexrelid
        WHERE i.indrelid = 'public.users'::regclass
          AND idx.relname = 'users_email_active_uq'
          AND i.indisunique
          AND i.indisvalid
          AND i.indisready
    ) THEN
        RAISE EXCEPTION
            'Migration 000011: verified email unique index is required';
    END IF;

    IF TO_REGCLASS('public.auth_email_otp_challenges') IS NOT NULL THEN
        RAISE EXCEPTION
            'Migration 000011: auth_email_otp_challenges already exists; inspect database before continuing';
    END IF;
END $$;

-- ============================================================
-- 2. OTP CHALLENGE TABLE
-- ============================================================


CREATE TABLE public.auth_email_otp_challenges (
    id UUID PRIMARY KEY,

    purpose VARCHAR(24) NOT NULL,

    email TEXT NOT NULL,

    user_id UUID NULL,

-- HMAC-SHA-256 digest of the OTP.
-- Must be NULL after verification or terminal state.
code_digest BYTEA NULL,
status VARCHAR(16) NOT NULL DEFAULT 'PENDING',

-- Invalid OTP submissions.
-- This counter must never decrease during the challenge lifecycle.
attempt_count INTEGER NOT NULL DEFAULT 0,

-- Successful resend operations.
resend_count INTEGER NOT NULL DEFAULT 0,

-- Initial OTP generation is generation 1.
-- Every resend increments this value.
code_generation INTEGER NOT NULL DEFAULT 1,
created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
last_sent_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

-- Expiration of the currently issued OTP.
-- Updated when an OTP is successfully resent.
expires_at TIMESTAMPTZ NOT NULL, verified_at TIMESTAMPTZ NULL,

-- Set when the verified challenge is consumed to issue
-- a Registration Grant or Recovery Grant.
consumed_at TIMESTAMPTZ NULL,

-- --------------------------------------------------------
-- Account reference
-- --------------------------------------------------------

CONSTRAINT auth_email_otp_user_fk FOREIGN KEY (user_id) REFERENCES public.users (id) ON DELETE CASCADE,

-- --------------------------------------------------------
-- Purpose
-- --------------------------------------------------------

CONSTRAINT auth_email_otp_purpose_chk CHECK (
    purpose IN (
        'REGISTRATION',
        'ACCOUNT_RECOVERY'
    )
),

-- --------------------------------------------------------
-- Canonical email identity
-- --------------------------------------------------------

CONSTRAINT auth_email_otp_email_chk CHECK (
    email <> ''
    AND email = BTRIM(email)
    AND CHAR_LENGTH(email) <= 254
    AND email COLLATE "C" = LOWER(email COLLATE "C")
),

-- --------------------------------------------------------
-- Purpose and user binding
--
-- Registration:
--   No account exists yet.
--   user_id must be NULL.
--
-- Account Recovery:
--   The account must already be resolved by the backend.
--   user_id must not be NULL.
-- --------------------------------------------------------

CONSTRAINT auth_email_otp_purpose_user_chk CHECK (
    (
        purpose = 'REGISTRATION'
        AND user_id IS NULL
    )
    OR (
        purpose = 'ACCOUNT_RECOVERY'
        AND user_id IS NOT NULL
    )
),

-- --------------------------------------------------------
-- Status
-- --------------------------------------------------------

CONSTRAINT auth_email_otp_status_chk CHECK (
    status IN (
        'PENDING',
        'VERIFIED',
        'CONSUMED',
        'EXPIRED',
        'LOCKED',
        'SUPERSEDED'
    )
),

-- --------------------------------------------------------
-- Counter integrity
-- --------------------------------------------------------

CONSTRAINT auth_email_otp_attempt_count_chk CHECK (attempt_count >= 0),
CONSTRAINT auth_email_otp_resend_count_chk CHECK (resend_count >= 0),
CONSTRAINT auth_email_otp_generation_chk CHECK (code_generation >= 1),

-- --------------------------------------------------------
-- OTP digest and lifecycle consistency
--
-- PENDING:
--   A 32-byte HMAC digest must exist.
--
-- VERIFIED:
--   OTP has been verified.
--   Digest is erased.
--
-- CONSUMED:
--   Verified challenge has been consumed by grant creation.
--
-- EXPIRED / LOCKED:
--   OTP cannot be used anymore.
--
-- SUPERSEDED:
--   Replaced by a new challenge flow.
--   verified_at may remain populated if the challenge
--   had already been verified.
-- --------------------------------------------------------

CONSTRAINT auth_email_otp_digest_state_chk
        CHECK (
            (
                status = 'PENDING'
                AND code_digest IS NOT NULL
                AND OCTET_LENGTH(code_digest) = 32
                AND verified_at IS NULL
                AND consumed_at IS NULL
            )
            OR
            (
                status = 'VERIFIED'
                AND code_digest IS NULL
                AND verified_at IS NOT NULL
                AND consumed_at IS NULL
            )
            OR
            (
                status = 'CONSUMED'
                AND code_digest IS NULL
                AND verified_at IS NOT NULL
                AND consumed_at IS NOT NULL
            )
            OR
            (
                status IN ('EXPIRED', 'LOCKED')
                AND code_digest IS NULL
                AND verified_at IS NULL
                AND consumed_at IS NULL
            )
            OR
            (
                status = 'SUPERSEDED'
                AND code_digest IS NULL
                AND consumed_at IS NULL
            )
        )
);

-- ============================================================
-- 3. ACTIVE CHALLENGE UNIQUENESS
-- ============================================================

-- Only one active challenge is allowed for each:
--   purpose + canonical email.
--
-- PENDING and VERIFIED are considered active.
-- Resend updates the existing row instead of creating a new row.

CREATE UNIQUE INDEX auth_email_otp_active_email_uq ON public.auth_email_otp_challenges (purpose, email COLLATE "C")
WHERE
    status IN ('PENDING', 'VERIFIED');

-- ============================================================
-- 4. EXPIRY INDEX
-- ============================================================

-- Supports cleanup and inspection of pending challenges.

CREATE INDEX auth_email_otp_pending_expiry_idx ON public.auth_email_otp_challenges (expires_at)
WHERE
    status = 'PENDING';

-- ============================================================
-- 5. USER CHALLENGE HISTORY INDEX
-- ============================================================

-- Supports recovery challenge lookup and account-level review.

CREATE INDEX auth_email_otp_user_history_idx ON public.auth_email_otp_challenges (user_id, created_at DESC)
WHERE
    user_id IS NOT NULL;

-- ============================================================
-- 6. IDENTITY VALIDATION FUNCTION
-- ============================================================

CREATE FUNCTION public.validate_auth_email_otp_challenge_identity()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path = pg_catalog, public
AS $function$
DECLARE
    v_user_email TEXT;
    v_email_verified_at TIMESTAMPTZ;
    v_deleted_at TIMESTAMPTZ;
BEGIN

    IF NEW.purpose = 'REGISTRATION' THEN

        IF NEW.user_id IS NOT NULL THEN
            RAISE EXCEPTION USING
                ERRCODE = '23514',
                CONSTRAINT = 'auth_email_otp_purpose_user_chk',
                MESSAGE = 'Registration challenge cannot reference an existing user';
        END IF;

        -- Do not issue Registration OTP for an email already
        -- linked to a non-soft-deleted account.

        IF EXISTS (
            SELECT 1
            FROM public.users u
            WHERE u.email = NEW.email
              AND u.deleted_at IS NULL
        ) THEN
            RAISE EXCEPTION USING
                ERRCODE = '23514',
                CONSTRAINT = 'auth_email_otp_registration_email_available_chk',
                MESSAGE = 'Registration email is already associated with an active account';
        END IF;

    ELSIF NEW.purpose = 'ACCOUNT_RECOVERY' THEN

        -- Lock the resolved account row while validating the
        -- recovery email binding.

        SELECT
            u.email,
            u.email_verified_at,
            u.deleted_at

        INTO
            v_user_email,
            v_email_verified_at,
            v_deleted_at

        FROM public.users u

        WHERE u.id = NEW.user_id

        FOR SHARE;

        IF NOT FOUND THEN
            RAISE EXCEPTION USING
                ERRCODE = '23514',
                CONSTRAINT = 'auth_email_otp_recovery_user_binding_chk',
                MESSAGE = 'Recovery challenge account does not exist';
        END IF;

        IF v_user_email IS DISTINCT FROM NEW.email
           OR v_email_verified_at IS NULL
           OR v_deleted_at IS NOT NULL
        THEN
            RAISE EXCEPTION USING
                ERRCODE = '23514',
                CONSTRAINT = 'auth_email_otp_recovery_email_binding_chk',
                MESSAGE = 'Recovery challenge email is not bound to the verified active account';
        END IF;

    END IF;

    RETURN NEW;
END;
$function$;

CREATE TRIGGER auth_email_otp_identity_guard
BEFORE INSERT OR UPDATE OF purpose, email, user_id
ON public.auth_email_otp_challenges
FOR EACH ROW
EXECUTE FUNCTION public.validate_auth_email_otp_challenge_identity();

-- ============================================================
-- 7. COUNTER MONOTONICITY FUNCTION
-- ============================================================

CREATE FUNCTION public.enforce_auth_email_otp_counter_monotonicity()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path = pg_catalog, public
AS $function$
BEGIN

    -- Failed attempts can never be reset.

    IF NEW.attempt_count < OLD.attempt_count THEN
        RAISE EXCEPTION USING
            ERRCODE = '23514',
            CONSTRAINT = 'auth_email_otp_attempt_count_monotonic_chk',
            MESSAGE = 'OTP attempt_count cannot decrease';
    END IF;


    -- Resend and generation counters can never decrease.

    IF NEW.resend_count < OLD.resend_count
       OR NEW.code_generation < OLD.code_generation
    THEN
        RAISE EXCEPTION USING
            ERRCODE = '23514',
            CONSTRAINT = 'auth_email_otp_resend_counter_monotonic_chk',
            MESSAGE = 'OTP resend counters cannot decrease';
    END IF;


    -- Every resend must increment both counters exactly once.
    -- Resend is only allowed while reactivating an expired
    -- challenge or rotating a pending challenge.

    IF NEW.resend_count <> OLD.resend_count
       OR NEW.code_generation <> OLD.code_generation
    THEN

        IF NEW.resend_count <> OLD.resend_count + 1
           OR NEW.code_generation <> OLD.code_generation + 1
           OR OLD.status NOT IN ('PENDING', 'EXPIRED')
           OR NEW.status <> 'PENDING'
           OR NEW.code_digest IS NULL
        THEN
            RAISE EXCEPTION USING
                ERRCODE = '23514',
                CONSTRAINT = 'auth_email_otp_resend_generation_pair_chk',
                MESSAGE = 'Every OTP resend must increment resend_count and code_generation together and issue a new pending digest';
        END IF;

    END IF;


    -- A newly issued digest must be accompanied by a resend
    -- counter update, unless this is the initial INSERT.
    -- This trigger only handles UPDATE operations.

    IF NEW.code_digest IS NOT NULL
       AND NEW.code_digest IS DISTINCT FROM OLD.code_digest
       AND NEW.resend_count = OLD.resend_count
       AND NEW.code_generation = OLD.code_generation
    THEN
        RAISE EXCEPTION USING
            ERRCODE = '23514',
            CONSTRAINT = 'auth_email_otp_digest_rotation_chk',
            MESSAGE = 'Replacing an OTP digest requires a resend generation update';
    END IF;

    RETURN NEW;
END;
$function$;

CREATE TRIGGER auth_email_otp_counter_guard
BEFORE UPDATE OF attempt_count, resend_count, code_generation, code_digest
ON public.auth_email_otp_challenges
FOR EACH ROW
EXECUTE FUNCTION public.enforce_auth_email_otp_counter_monotonicity();

-- ============================================================
-- 8. STATE TRANSITION FUNCTION
-- ============================================================

CREATE FUNCTION public.enforce_auth_email_otp_state_transition()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path = pg_catalog, public
AS $function$
BEGIN

    IF NEW.status = OLD.status THEN
        RETURN NEW;
    END IF;

    -- PENDING can be verified, expired, locked or superseded.

    IF OLD.status = 'PENDING'
       AND NEW.status IN (
           'VERIFIED',
           'EXPIRED',
           'LOCKED',
           'SUPERSEDED'
       )
    THEN
        RETURN NEW;
    END IF;


    -- An expired challenge can be resent using the same row,
    -- preserving the previous failed-attempt tally.

    IF OLD.status = 'EXPIRED'
       AND NEW.status IN (
           'PENDING',
           'SUPERSEDED'
       )
    THEN
        RETURN NEW;
    END IF;


    -- A verified challenge can be consumed by grant creation
    -- or superseded if its flow is abandoned.

    IF OLD.status = 'VERIFIED'
       AND NEW.status IN (
           'CONSUMED',
           'SUPERSEDED'
       )
    THEN
        RETURN NEW;
    END IF;


    RAISE EXCEPTION USING
        ERRCODE = '23514',
        CONSTRAINT = 'auth_email_otp_state_transition_chk',
        MESSAGE = 'Invalid OTP challenge state transition';

END;
$function$;

CREATE TRIGGER auth_email_otp_state_guard
BEFORE UPDATE OF status
ON public.auth_email_otp_challenges
FOR EACH ROW
EXECUTE FUNCTION public.enforce_auth_email_otp_state_transition();

-- ============================================================
-- 9. DOCUMENTATION
-- ============================================================

COMMENT ON TABLE public.auth_email_otp_challenges IS 'Server-managed email OTP challenge workflows for Registration and Account Recovery. Plaintext OTP values must never be stored.';

COMMENT ON COLUMN public.auth_email_otp_challenges.id IS 'Stable challenge identifier. The identifier remains unchanged across OTP resends.';

COMMENT ON COLUMN public.auth_email_otp_challenges.purpose IS 'OTP purpose: REGISTRATION or ACCOUNT_RECOVERY.';

COMMENT ON COLUMN public.auth_email_otp_challenges.email IS 'Canonical lowercase email address to which the OTP challenge is bound.';

COMMENT ON COLUMN public.auth_email_otp_challenges.user_id IS 'Server-resolved account identifier for ACCOUNT_RECOVERY. Must be NULL for REGISTRATION.';

COMMENT ON COLUMN public.auth_email_otp_challenges.code_digest IS '32-byte HMAC-SHA-256 digest of the OTP. The HMAC key must remain outside the database.';

COMMENT ON COLUMN public.auth_email_otp_challenges.attempt_count IS 'Failed OTP verification attempts. This value must never decrease during resend.';

COMMENT ON COLUMN public.auth_email_otp_challenges.resend_count IS 'Number of successful OTP resend operations for the same challenge.';

COMMENT ON COLUMN public.auth_email_otp_challenges.code_generation IS 'OTP generation version. Initial generation is 1 and increments with every resend.';

COMMENT ON COLUMN public.auth_email_otp_challenges.expires_at IS 'Expiration timestamp of the currently issued OTP digest.';

COMMENT ON COLUMN public.auth_email_otp_challenges.verified_at IS 'Timestamp when the OTP was successfully verified.';

COMMENT ON COLUMN public.auth_email_otp_challenges.consumed_at IS 'Timestamp when a verified challenge was consumed to issue its purpose-bound grant.';

-- ============================================================
-- 10. FINAL VALIDATION
-- ============================================================

DO $$
DECLARE
    v_table_exists BOOLEAN;
    v_active_index_valid BOOLEAN;
    v_expiry_index_valid BOOLEAN;
    v_identity_trigger BOOLEAN;
    v_counter_trigger BOOLEAN;
    v_state_trigger BOOLEAN;
BEGIN

    v_table_exists :=
        TO_REGCLASS('public.auth_email_otp_challenges') IS NOT NULL;

    IF NOT v_table_exists THEN
        RAISE EXCEPTION
            'Migration 000011: OTP challenge table validation failed';
    END IF;


    SELECT EXISTS (
        SELECT 1
        FROM pg_index i
        JOIN pg_class idx
            ON idx.oid = i.indexrelid
        WHERE i.indrelid =
            'public.auth_email_otp_challenges'::regclass
          AND idx.relname = 'auth_email_otp_active_email_uq'
          AND i.indisunique
          AND i.indisvalid
          AND i.indisready
    )
    INTO v_active_index_valid;

    IF NOT v_active_index_valid THEN
        RAISE EXCEPTION
            'Migration 000011: active OTP index validation failed';
    END IF;


    SELECT EXISTS (
        SELECT 1
        FROM pg_index i
        JOIN pg_class idx
            ON idx.oid = i.indexrelid
        WHERE i.indrelid =
            'public.auth_email_otp_challenges'::regclass
          AND idx.relname = 'auth_email_otp_pending_expiry_idx'
          AND i.indisvalid
          AND i.indisready
    )
    INTO v_expiry_index_valid;

    IF NOT v_expiry_index_valid THEN
        RAISE EXCEPTION
            'Migration 000011: OTP expiry index validation failed';
    END IF;


    SELECT EXISTS (
        SELECT 1
        FROM pg_trigger
        WHERE tgrelid =
            'public.auth_email_otp_challenges'::regclass
          AND tgname = 'auth_email_otp_identity_guard'
          AND NOT tgisinternal
          AND tgenabled = 'O'
    )
    INTO v_identity_trigger;


    SELECT EXISTS (
        SELECT 1
        FROM pg_trigger
        WHERE tgrelid =
            'public.auth_email_otp_challenges'::regclass
          AND tgname = 'auth_email_otp_counter_guard'
          AND NOT tgisinternal
          AND tgenabled = 'O'
    )
    INTO v_counter_trigger;


    SELECT EXISTS (
        SELECT 1
        FROM pg_trigger
        WHERE tgrelid =
            'public.auth_email_otp_challenges'::regclass
          AND tgname = 'auth_email_otp_state_guard'
          AND NOT tgisinternal
          AND tgenabled = 'O'
    )
    INTO v_state_trigger;


    IF NOT v_identity_trigger
       OR NOT v_counter_trigger
       OR NOT v_state_trigger
    THEN
        RAISE EXCEPTION
            'Migration 000011: OTP trigger validation failed';
    END IF;

END $$;

COMMIT;