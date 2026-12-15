BEGIN;

-- ============================================================
-- ROLLBACK MIGRATION 000015
-- AUTH EMAIL OTP DELIVERY OUTBOX
--
-- WARNING:
-- Drops auth_email_otp_deliveries and its delivery history.
-- Stop all OTP delivery workers before executing.
-- ============================================================

-- ------------------------------------------------------------
-- 1. PRE-FLIGHT
-- ------------------------------------------------------------

DO $$
BEGIN
    IF TO_REGCLASS('public.auth_email_otp_challenges') IS NULL THEN
        RAISE EXCEPTION
            'Rollback 000015: OTP challenge table does not exist';
    END IF;

    IF TO_REGCLASS('public.auth_email_otp_deliveries') IS NULL THEN
        RAISE EXCEPTION
            'Rollback 000015: OTP delivery table does not exist';
    END IF;

    IF EXISTS (
        SELECT 1
        FROM public.auth_email_otp_deliveries
        WHERE status = 'PROCESSING'
    ) THEN
        RAISE EXCEPTION
            'Rollback 000015: processing deliveries exist; stop and drain workers first';
    END IF;

    IF EXISTS (
        SELECT 1
        FROM public.auth_email_otp_challenges
        WHERE code_generation > 2147483647
    ) THEN
        RAISE EXCEPTION
            'Rollback 000015: code_generation exceeds INTEGER range';
    END IF;
END;
$$;

-- ------------------------------------------------------------
-- 2. REMOVE DELIVERY-PENDING STATE
-- ------------------------------------------------------------

-- A challenge without a successfully delivered OTP cannot remain
-- reusable after its outbox is removed.

UPDATE public.auth_email_otp_challenges
SET
    status = 'EXPIRED',
    code_digest = NULL,
    verified_at = NULL,
    consumed_at = NULL,
    updated_at = clock_timestamp()
WHERE
    status = 'DELIVERY_PENDING';

-- Migration 000011 requires these columns to be NOT NULL.
-- For challenges without a successful delivery, created_at is
-- used only as a compatibility timestamp for terminal states.
UPDATE public.auth_email_otp_challenges
SET
    last_sent_at = COALESCE(last_sent_at, created_at),
    expires_at = COALESCE(
        expires_at,
        COALESCE(last_sent_at, created_at)
    )
WHERE
    last_sent_at IS NULL
    OR expires_at IS NULL;

-- ------------------------------------------------------------
-- 3. DROP DELIVERY OUTBOX
-- ------------------------------------------------------------

DROP TABLE public.auth_email_otp_deliveries;

DROP FUNCTION public.validate_auth_email_otp_delivery_identity ();

-- ------------------------------------------------------------
-- 4. REMOVE NEW INDEXES
-- ------------------------------------------------------------

DROP INDEX IF EXISTS public.auth_email_otp_identity_history_idx;

DROP INDEX IF EXISTS public.auth_email_otp_active_email_uq;

-- ------------------------------------------------------------
-- 5. REMOVE NEW CHALLENGE CONSTRAINTS
-- ------------------------------------------------------------

ALTER TABLE public.auth_email_otp_challenges
DROP CONSTRAINT auth_email_otp_generation_resend_chk;

ALTER TABLE public.auth_email_otp_challenges
DROP CONSTRAINT auth_email_otp_status_chk;

ALTER TABLE public.auth_email_otp_challenges
DROP CONSTRAINT auth_email_otp_digest_state_chk;

-- ------------------------------------------------------------
-- 6. RESTORE MIGRATION 000011 COLUMN REQUIREMENTS
-- ------------------------------------------------------------

ALTER TABLE public.auth_email_otp_challenges
ALTER COLUMN last_sent_at
SET DEFAULT CURRENT_TIMESTAMP,
ALTER COLUMN last_sent_at
SET NOT NULL,
ALTER COLUMN expires_at
SET NOT NULL;

-- ------------------------------------------------------------
-- 7. RESTORE ORIGINAL STATUS CONSTRAINT
-- ------------------------------------------------------------

ALTER TABLE public.auth_email_otp_challenges
ADD CONSTRAINT auth_email_otp_status_chk CHECK (
    status IN (
        'PENDING',
        'VERIFIED',
        'CONSUMED',
        'EXPIRED',
        'LOCKED',
        'SUPERSEDED'
    )
);

-- ------------------------------------------------------------
-- 8. RESTORE ORIGINAL DIGEST STATE CONSTRAINT
-- ------------------------------------------------------------

ALTER TABLE public.auth_email_otp_challenges
ADD CONSTRAINT auth_email_otp_digest_state_chk CHECK (
    (
        status = 'PENDING'
        AND code_digest IS NOT NULL
        AND OCTET_LENGTH(code_digest) = 32
        AND verified_at IS NULL
        AND consumed_at IS NULL
    )
    OR (
        status = 'VERIFIED'
        AND code_digest IS NULL
        AND verified_at IS NOT NULL
        AND consumed_at IS NULL
    )
    OR (
        status = 'CONSUMED'
        AND code_digest IS NULL
        AND verified_at IS NOT NULL
        AND consumed_at IS NOT NULL
    )
    OR (
        status IN ('EXPIRED', 'LOCKED')
        AND code_digest IS NULL
        AND verified_at IS NULL
        AND consumed_at IS NULL
    )
    OR (
        status = 'SUPERSEDED'
        AND code_digest IS NULL
        AND consumed_at IS NULL
    )
);

-- ------------------------------------------------------------
-- 9. RESTORE ORIGINAL ACTIVE CHALLENGE INDEX
-- ------------------------------------------------------------

CREATE UNIQUE INDEX auth_email_otp_active_email_uq ON public.auth_email_otp_challenges (purpose, email COLLATE "C")
WHERE
    status IN ('PENDING', 'VERIFIED');

-- ------------------------------------------------------------
-- 10. RESTORE ORIGINAL COUNTER FUNCTION
-- ------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.enforce_auth_email_otp_counter_monotonicity()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path = pg_catalog, public
AS $function$
BEGIN
    IF NEW.attempt_count < OLD.attempt_count THEN
        RAISE EXCEPTION USING
            ERRCODE = '23514',
            CONSTRAINT = 'auth_email_otp_attempt_count_monotonic_chk',
            MESSAGE = 'OTP attempt_count cannot decrease';
    END IF;

    IF NEW.resend_count < OLD.resend_count
       OR NEW.code_generation < OLD.code_generation
    THEN
        RAISE EXCEPTION USING
            ERRCODE = '23514',
            CONSTRAINT = 'auth_email_otp_resend_counter_monotonic_chk',
            MESSAGE = 'OTP resend counters cannot decrease';
    END IF;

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

-- ------------------------------------------------------------
-- 11. RESTORE ORIGINAL STATE TRANSITION FUNCTION
-- ------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.enforce_auth_email_otp_state_transition()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path = pg_catalog, public
AS $function$
BEGIN
    IF NEW.status = OLD.status THEN
        RETURN NEW;
    END IF;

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

    IF OLD.status = 'EXPIRED'
       AND NEW.status IN ('PENDING', 'SUPERSEDED')
    THEN
        RETURN NEW;
    END IF;

    IF OLD.status = 'VERIFIED'
       AND NEW.status IN ('CONSUMED', 'SUPERSEDED')
    THEN
        RETURN NEW;
    END IF;

    RAISE EXCEPTION USING
        ERRCODE = '23514',
        CONSTRAINT = 'auth_email_otp_state_transition_chk',
        MESSAGE = 'Invalid OTP challenge state transition';
END;
$function$;

-- ------------------------------------------------------------
-- 12. FINAL VALIDATION
-- ------------------------------------------------------------

DO $$
DECLARE
    v_status_constraint BOOLEAN;
    v_digest_constraint BOOLEAN;
    v_active_index BOOLEAN;
    v_no_delivery_pending BOOLEAN;
    v_timestamps_not_null BOOLEAN;
BEGIN
    SELECT EXISTS (
        SELECT 1
        FROM pg_constraint
        WHERE conrelid = 'public.auth_email_otp_challenges'::regclass
          AND conname = 'auth_email_otp_status_chk'
          AND convalidated
    )
    INTO v_status_constraint;

    SELECT EXISTS (
        SELECT 1
        FROM pg_constraint
        WHERE conrelid = 'public.auth_email_otp_challenges'::regclass
          AND conname = 'auth_email_otp_digest_state_chk'
          AND convalidated
    )
    INTO v_digest_constraint;

    SELECT EXISTS (
        SELECT 1
        FROM pg_index i
        JOIN pg_class idx ON idx.oid = i.indexrelid
        WHERE i.indrelid = 'public.auth_email_otp_challenges'::regclass
          AND idx.relname = 'auth_email_otp_active_email_uq'
          AND i.indisunique
          AND i.indisvalid
          AND i.indisready
    )
    INTO v_active_index;

    SELECT NOT EXISTS (
        SELECT 1
        FROM public.auth_email_otp_challenges
        WHERE status = 'DELIVERY_PENDING'
    )
    INTO v_no_delivery_pending;

    SELECT
        (
            SELECT is_nullable = 'NO'
            FROM information_schema.columns
            WHERE table_schema = 'public'
              AND table_name = 'auth_email_otp_challenges'
              AND column_name = 'last_sent_at'
        )
        AND
        (
            SELECT is_nullable = 'NO'
            FROM information_schema.columns
            WHERE table_schema = 'public'
              AND table_name = 'auth_email_otp_challenges'
              AND column_name = 'expires_at'
        )
    INTO v_timestamps_not_null;

    IF NOT v_status_constraint
       OR NOT v_digest_constraint
       OR NOT v_active_index
       OR NOT v_no_delivery_pending
       OR NOT v_timestamps_not_null
    THEN
        RAISE EXCEPTION
            'Rollback 000015: restored OTP challenge schema validation failed';
    END IF;
END;
$$;

COMMIT;