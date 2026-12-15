BEGIN;

-- ============================================================
-- MIGRATION 000015
-- AUTH EMAIL OTP DELIVERY OUTBOX
--
-- Depends on:
--   000011_auth_email_otp_challenges
--   000012_auth_registration_grants
--   000013_registration_grant_digest_nullable
--   000014_auth_account_recovery_grants
--
-- Purpose:
--   Separate OTP challenge state from email delivery state.
--
-- Security:
--   - Plaintext OTP is never stored in PostgreSQL.
--   - OTP digest is stored in the outbox until delivery succeeds.
--   - OTP payload is encrypted using AES-256-GCM.
--   - HMAC and encryption keys are separate secrets.
--   - Countdown starts only after SMTP acceptance is committed.
-- ============================================================

-- ------------------------------------------------------------
-- 1. PRE-FLIGHT VALIDATION
-- ------------------------------------------------------------

DO $$
BEGIN
    IF TO_REGCLASS('public.auth_email_otp_challenges') IS NULL THEN
        RAISE EXCEPTION
            'Migration 000015: auth_email_otp_challenges does not exist';
    END IF;

    IF EXISTS (
        SELECT 1
        FROM pg_constraint
        WHERE conrelid = 'public.auth_email_otp_challenges'::regclass
          AND conname IN (
              'auth_email_otp_status_chk',
              'auth_email_otp_digest_state_chk'
          )
          AND contype <> 'c'
    ) THEN
        RAISE EXCEPTION
            'Migration 000015: unexpected existing constraint definition';
    END IF;

    IF TO_REGCLASS('public.auth_email_otp_deliveries') IS NOT NULL THEN
        RAISE EXCEPTION
            'Migration 000015: auth_email_otp_deliveries already exists; inspect database before continuing';
    END IF;
END;
$$;

-- ------------------------------------------------------------
-- 2. CHALLENGE DELIVERY TIMESTAMPS
-- ------------------------------------------------------------

-- Initial challenge creation is not successful email delivery.
-- These values are populated only after SMTP accepts the message.

ALTER TABLE public.auth_email_otp_challenges
ALTER COLUMN last_sent_at
DROP NOT NULL,
ALTER COLUMN last_sent_at
DROP DEFAULT,
ALTER COLUMN expires_at
DROP NOT NULL;

COMMENT ON COLUMN public.auth_email_otp_challenges.last_sent_at IS 'Timestamp when the most recent OTP email was accepted by the SMTP server. NULL means no successful delivery has occurred.';

COMMENT ON COLUMN public.auth_email_otp_challenges.expires_at IS 'Expiration timestamp calculated from successful SMTP acceptance. NULL means the initial OTP has not been delivered.';

-- ------------------------------------------------------------
-- 3. CHALLENGE STATUS CONSTRAINT
-- ------------------------------------------------------------

ALTER TABLE public.auth_email_otp_challenges
DROP CONSTRAINT auth_email_otp_status_chk;

ALTER TABLE public.auth_email_otp_challenges
ADD CONSTRAINT auth_email_otp_status_chk CHECK (
    status IN (
        'DELIVERY_PENDING',
        'PENDING',
        'VERIFIED',
        'CONSUMED',
        'EXPIRED',
        'LOCKED',
        'SUPERSEDED'
    )
);

-- ------------------------------------------------------------
-- 4. CHALLENGE DIGEST STATE CONSTRAINT
-- ------------------------------------------------------------

ALTER TABLE public.auth_email_otp_challenges
DROP CONSTRAINT auth_email_otp_digest_state_chk;

ALTER TABLE public.auth_email_otp_challenges
ADD CONSTRAINT auth_email_otp_digest_state_chk CHECK (
    (
        status = 'DELIVERY_PENDING'
        AND code_digest IS NULL
        AND verified_at IS NULL
        AND consumed_at IS NULL
    )
    OR (
        status = 'PENDING'
        AND code_digest IS NOT NULL
        AND OCTET_LENGTH(code_digest) = 32
        AND last_sent_at IS NOT NULL
        AND expires_at IS NOT NULL
        AND verified_at IS NULL
        AND consumed_at IS NULL
    )
    OR (
        status = 'VERIFIED'
        AND code_digest IS NULL
        AND last_sent_at IS NOT NULL
        AND expires_at IS NOT NULL
        AND verified_at IS NOT NULL
        AND consumed_at IS NULL
    )
    OR (
        status = 'CONSUMED'
        AND code_digest IS NULL
        AND last_sent_at IS NOT NULL
        AND expires_at IS NOT NULL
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

-- Each successful resend increments both values exactly once.
-- Generation 1 is the initial delivery.
ALTER TABLE public.auth_email_otp_challenges
ADD CONSTRAINT auth_email_otp_generation_resend_chk CHECK (
    code_generation = resend_count + 1
);

-- ------------------------------------------------------------
-- 5. ACTIVE CHALLENGE UNIQUENESS
-- ------------------------------------------------------------

DROP INDEX public.auth_email_otp_active_email_uq;

CREATE UNIQUE INDEX auth_email_otp_active_email_uq ON public.auth_email_otp_challenges (purpose, email COLLATE "C")
WHERE
    status IN (
        'DELIVERY_PENDING',
        'PENDING',
        'VERIFIED'
    );

-- Supports account-based resume and latest challenge lookup.
CREATE INDEX auth_email_otp_identity_history_idx ON public.auth_email_otp_challenges (
    purpose,
    email COLLATE "C",
    user_id,
    created_at DESC
);

-- ------------------------------------------------------------
-- 6. EMAIL DELIVERY OUTBOX
-- ------------------------------------------------------------


CREATE TABLE public.auth_email_otp_deliveries (
    id UUID PRIMARY KEY,

    challenge_id UUID NOT NULL
        REFERENCES public.auth_email_otp_challenges(id)
        ON DELETE CASCADE,

    delivery_kind VARCHAR(12) NOT NULL,

-- OTP generation being delivered.
generation BIGINT NOT NULL,

-- State that must still be valid when the delivery is queued.
expected_status VARCHAR(16) NOT NULL,
expected_generation BIGINT NOT NULL,
expected_code_digest BYTEA NULL,

-- Digest becomes active on the challenge only after SMTP
-- accepts the message and the completion transaction succeeds.
code_digest BYTEA NOT NULL,

-- AES-256-GCM encrypted OTP payload.
encryption_key_id VARCHAR(64) NOT NULL,
code_nonce BYTEA NOT NULL,
code_ciphertext BYTEA NOT NULL,
status VARCHAR(16) NOT NULL DEFAULT 'QUEUED',

-- Delivery attempts are separate from OTP verification attempts.
attempt_count INTEGER NOT NULL DEFAULT 0,
available_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
locked_until TIMESTAMPTZ NULL,
lease_token UUID NULL,
last_error_code VARCHAR(64) NULL,
created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
sent_at TIMESTAMPTZ NULL,
failed_at TIMESTAMPTZ NULL,

-- --------------------------------------------------------
-- Delivery kind and generation binding
-- --------------------------------------------------------

CONSTRAINT auth_email_otp_delivery_kind_chk CHECK (
    delivery_kind IN ('INITIAL', 'RESEND')
),
CONSTRAINT auth_email_otp_delivery_generation_chk CHECK (
    generation >= 1
    AND expected_generation >= 1
    AND (
        (
            delivery_kind = 'INITIAL'
            AND generation = 1
            AND expected_generation = 1
            AND expected_status = 'DELIVERY_PENDING'
            AND expected_code_digest IS NULL
        )
        OR (
            delivery_kind = 'RESEND'
            AND generation = expected_generation + 1
            AND (
                (
                    expected_status = 'PENDING'
                    AND expected_code_digest IS NOT NULL
                    AND OCTET_LENGTH(expected_code_digest) = 32
                )
                OR (
                    expected_status = 'EXPIRED'
                    AND expected_code_digest IS NULL
                )
            )
        )
    )
),

-- --------------------------------------------------------
-- Digest and encryption payload integrity
-- --------------------------------------------------------

CONSTRAINT auth_email_otp_delivery_digest_chk CHECK (
    OCTET_LENGTH(code_digest) = 32
),
CONSTRAINT auth_email_otp_delivery_key_id_chk CHECK (
    encryption_key_id <> ''
    AND encryption_key_id = BTRIM(encryption_key_id)
),
CONSTRAINT auth_email_otp_delivery_nonce_chk CHECK (OCTET_LENGTH(code_nonce) = 12),
CONSTRAINT auth_email_otp_delivery_ciphertext_chk CHECK (
    OCTET_LENGTH(code_ciphertext) >= 22
    AND OCTET_LENGTH(code_ciphertext) <= 512
),

-- --------------------------------------------------------
-- Delivery state
-- --------------------------------------------------------

CONSTRAINT auth_email_otp_delivery_status_chk
    CHECK (
        status IN (
            'QUEUED',
            'PROCESSING',
            'SENT',
            'FAILED',
            'CANCELLED'
        )
    ),

    CONSTRAINT auth_email_otp_delivery_attempt_chk
    CHECK (attempt_count >= 0),

    CONSTRAINT auth_email_otp_delivery_lease_chk
    CHECK (
        (
            status = 'PROCESSING'
            AND locked_until IS NOT NULL
            AND lease_token IS NOT NULL
        )
        OR
        (
            status <> 'PROCESSING'
            AND locked_until IS NULL
            AND lease_token IS NULL
        )
    ),

    CONSTRAINT auth_email_otp_delivery_terminal_time_chk
    CHECK (
        (
            status = 'SENT'
            AND sent_at IS NOT NULL
            AND failed_at IS NULL
        )
        OR
        (
            status = 'FAILED'
            AND sent_at IS NULL
            AND failed_at IS NOT NULL
        )
        OR
        (
            status IN ('QUEUED', 'PROCESSING', 'CANCELLED')
            AND sent_at IS NULL
            AND failed_at IS NULL
        )
    ),

    CONSTRAINT auth_email_otp_delivery_error_code_chk
    CHECK (
        last_error_code IS NULL
        OR last_error_code ~ '^[A-Z0-9_]{1,64}$'
    ),

    CONSTRAINT auth_email_otp_delivery_challenge_generation_uq
    UNIQUE (challenge_id, generation)
);

-- At most one queued or processing delivery per challenge.
CREATE UNIQUE INDEX auth_email_otp_delivery_active_uq ON public.auth_email_otp_deliveries (challenge_id)
WHERE
    status IN ('QUEUED', 'PROCESSING');

-- Worker queue lookup.
CREATE INDEX auth_email_otp_delivery_queue_idx ON public.auth_email_otp_deliveries (available_at, created_at)
WHERE
    status = 'QUEUED';

-- Delivery audit/history lookup.
CREATE INDEX auth_email_otp_delivery_history_idx ON public.auth_email_otp_deliveries (challenge_id, created_at DESC);

-- ------------------------------------------------------------
-- 7. DELIVERY IDENTITY GUARD
-- ------------------------------------------------------------

CREATE FUNCTION public.validate_auth_email_otp_delivery_identity()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path = pg_catalog, public
AS $function$
DECLARE
    v_status VARCHAR(16);
    v_generation BIGINT;
    v_code_digest BYTEA;
BEGIN
    SELECT
        status,
        code_generation,
        code_digest
    INTO
        v_status,
        v_generation,
        v_code_digest
    FROM public.auth_email_otp_challenges
    WHERE id = NEW.challenge_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION USING
            ERRCODE = '23503',
            CONSTRAINT = 'auth_email_otp_delivery_challenge_fk',
            MESSAGE = 'OTP delivery challenge does not exist';
    END IF;

    IF NEW.delivery_kind = 'INITIAL' THEN
        IF v_status <> 'DELIVERY_PENDING'
           OR v_generation <> 1
           OR v_code_digest IS NOT NULL
        THEN
            RAISE EXCEPTION USING
                ERRCODE = '23514',
                CONSTRAINT = 'auth_email_otp_initial_delivery_state_chk',
                MESSAGE = 'Initial OTP delivery requires a new delivery-pending challenge';
        END IF;

    ELSIF NEW.delivery_kind = 'RESEND' THEN
        IF v_generation <> NEW.expected_generation
           OR NEW.generation <> v_generation + 1
        THEN
            RAISE EXCEPTION USING
                ERRCODE = '23514',
                CONSTRAINT = 'auth_email_otp_resend_delivery_generation_chk',
                MESSAGE = 'OTP resend generation does not match the challenge';
        END IF;

        IF NEW.expected_status = 'PENDING' THEN
            IF v_status <> 'PENDING'
               OR v_code_digest IS DISTINCT FROM NEW.expected_code_digest
            THEN
                RAISE EXCEPTION USING
                    ERRCODE = '23514',
                    CONSTRAINT = 'auth_email_otp_resend_delivery_pending_state_chk',
                    MESSAGE = 'Pending OTP resend does not match the active challenge';
            END IF;

        ELSIF NEW.expected_status = 'EXPIRED' THEN
            IF v_status <> 'DELIVERY_PENDING'
               OR v_code_digest IS NOT NULL
            THEN
                RAISE EXCEPTION USING
                    ERRCODE = '23514',
                    CONSTRAINT = 'auth_email_otp_resend_delivery_expired_state_chk',
                    MESSAGE = 'Expired OTP resend requires a delivery-pending challenge';
            END IF;
        END IF;
    END IF;

    RETURN NEW;
END;
$function$;

CREATE TRIGGER auth_email_otp_delivery_identity_guard
BEFORE INSERT
ON public.auth_email_otp_deliveries
FOR EACH ROW
EXECUTE FUNCTION public.validate_auth_email_otp_delivery_identity();

-- ------------------------------------------------------------
-- 8. COUNTER MONOTONICITY FUNCTION
-- ------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.enforce_auth_email_otp_counter_monotonicity()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path = pg_catalog, public
AS $function$
DECLARE
    v_counters_changed BOOLEAN;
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

    v_counters_changed :=
        NEW.resend_count <> OLD.resend_count
        OR NEW.code_generation <> OLD.code_generation;

    IF v_counters_changed THEN
        IF NEW.resend_count <> OLD.resend_count + 1
           OR NEW.code_generation <> OLD.code_generation + 1
           OR NEW.status <> 'PENDING'
           OR NEW.code_digest IS NULL
           OR OLD.status NOT IN (
               'PENDING',
               'DELIVERY_PENDING'
           )
        THEN
            RAISE EXCEPTION USING
                ERRCODE = '23514',
                CONSTRAINT = 'auth_email_otp_resend_generation_pair_chk',
                MESSAGE = 'A successful OTP resend must increment both counters exactly once and activate a pending digest';
        END IF;
    END IF;

    IF NEW.code_digest IS NOT NULL
       AND NEW.code_digest IS DISTINCT FROM OLD.code_digest
    THEN
        IF OLD.code_digest IS NULL THEN
            -- Initial delivery: generation 1, no resend counter change.
            -- Expired resend: DELIVERY_PENDING with both counters +1.
            IF OLD.status <> 'DELIVERY_PENDING'
               OR NEW.status <> 'PENDING'
            THEN
                RAISE EXCEPTION USING
                    ERRCODE = '23514',
                    CONSTRAINT = 'auth_email_otp_digest_activation_chk',
                    MESSAGE = 'OTP digest can only be activated after successful delivery';
            END IF;

            IF NOT v_counters_changed
               AND (
                   OLD.code_generation <> 1
                   OR OLD.resend_count <> 0
               )
            THEN
                RAISE EXCEPTION USING
                    ERRCODE = '23514',
                    CONSTRAINT = 'auth_email_otp_initial_digest_generation_chk',
                    MESSAGE = 'Initial OTP digest activation must use generation 1';
            END IF;

        ELSE
            -- Replacing a previously delivered OTP requires a successful resend.
            IF NOT v_counters_changed THEN
                RAISE EXCEPTION USING
                    ERRCODE = '23514',
                    CONSTRAINT = 'auth_email_otp_digest_rotation_chk',
                    MESSAGE = 'Replacing an OTP digest requires a successful resend generation update';
            END IF;
        END IF;
    END IF;

    RETURN NEW;
END;
$function$;

-- ------------------------------------------------------------
-- 9. CHALLENGE STATE TRANSITION FUNCTION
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
       AND NEW.status IN (
           'DELIVERY_PENDING',
           'SUPERSEDED'
       )
    THEN
        RETURN NEW;
    END IF;

    IF OLD.status = 'DELIVERY_PENDING'
       AND NEW.status IN (
           'PENDING',
           'EXPIRED',
           'SUPERSEDED'
       )
    THEN
        RETURN NEW;
    END IF;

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

-- ------------------------------------------------------------
-- 10. DOCUMENTATION
-- ------------------------------------------------------------

COMMENT ON TABLE public.auth_email_otp_deliveries IS 'Transactional outbox for encrypted registration and account recovery OTP email delivery.';

COMMENT ON COLUMN public.auth_email_otp_deliveries.code_digest IS 'HMAC-SHA-256 digest staged for activation after successful SMTP acceptance.';

COMMENT ON COLUMN public.auth_email_otp_deliveries.code_nonce IS 'AES-256-GCM nonce for encrypted OTP payload.';

COMMENT ON COLUMN public.auth_email_otp_deliveries.code_ciphertext IS 'Encrypted six-digit OTP payload. Plaintext OTP must never be stored.';

COMMENT ON COLUMN public.auth_email_otp_deliveries.expected_code_digest IS 'Digest that must still be active when a resend is queued and completed.';

COMMENT ON COLUMN public.auth_email_otp_deliveries.lease_token IS 'Worker lease token preventing stale workers from completing or retrying a claimed delivery.';

COMMENT ON COLUMN public.auth_email_otp_challenges.status IS 'DELIVERY_PENDING means no new OTP digest is active until the email delivery is successfully committed.';

COMMIT;