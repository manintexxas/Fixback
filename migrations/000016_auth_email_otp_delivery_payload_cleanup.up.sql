BEGIN;

-- ============================================================
-- MIGRATION 000016:
-- AUTH EMAIL OTP DELIVERY PAYLOAD CLEANUP
--
-- Purpose:
--   Allow terminal delivery records to erase staged OTP secrets.
--
-- Retention:
--   QUEUED / PROCESSING:
--     Payload must remain available to the worker.
--
--   FAILED:
--     Payload must remain available for explicit retry.
--
--   SENT / CANCELLED:
--     Staged digest and encrypted OTP payload must be NULL.
--
-- Migration 000015 must already be applied.
-- ============================================================

-- ------------------------------------------------------------
-- 1. PRE-FLIGHT VALIDATION
-- ------------------------------------------------------------

DO $preflight$
DECLARE
    v_table REGCLASS;
BEGIN
    v_table := TO_REGCLASS(
        'public.auth_email_otp_deliveries'
    );

    IF v_table IS NULL THEN
        RAISE EXCEPTION
            'Migration 000016: auth_email_otp_deliveries does not exist; migration 000015 is required';
    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM information_schema.columns
        WHERE table_schema = 'public'
          AND table_name = 'auth_email_otp_deliveries'
          AND column_name = 'code_digest'
    ) OR NOT EXISTS (
        SELECT 1
        FROM information_schema.columns
        WHERE table_schema = 'public'
          AND table_name = 'auth_email_otp_deliveries'
          AND column_name = 'encryption_key_id'
    ) OR NOT EXISTS (
        SELECT 1
        FROM information_schema.columns
        WHERE table_schema = 'public'
          AND table_name = 'auth_email_otp_deliveries'
          AND column_name = 'code_nonce'
    ) OR NOT EXISTS (
        SELECT 1
        FROM information_schema.columns
        WHERE table_schema = 'public'
          AND table_name = 'auth_email_otp_deliveries'
          AND column_name = 'code_ciphertext'
    ) THEN
        RAISE EXCEPTION
            'Migration 000016: required OTP delivery payload columns are missing';
    END IF;

    IF EXISTS (
        SELECT 1
        FROM pg_constraint
        WHERE conrelid = v_table
          AND conname = 'auth_email_otp_delivery_payload_state_chk'
    ) THEN
        RAISE EXCEPTION
            'Migration 000016: payload state constraint already exists';
    END IF;

    IF EXISTS (
        SELECT 1
        FROM pg_trigger
        WHERE tgrelid = v_table
          AND tgname = 'auth_email_otp_delivery_payload_cleanup'
          AND NOT tgisinternal
    ) THEN
        RAISE EXCEPTION
            'Migration 000016: payload cleanup trigger already exists';
    END IF;

    IF EXISTS (
        SELECT 1
        FROM public.auth_email_otp_deliveries
        WHERE status NOT IN (
            'QUEUED',
            'PROCESSING',
            'SENT',
            'FAILED',
            'CANCELLED'
        )
    ) THEN
        RAISE EXCEPTION
            'Migration 000016: unknown OTP delivery status detected';
    END IF;
END
$preflight$;

-- ------------------------------------------------------------
-- 2. ALLOW NULL PAYLOAD COLUMNS
-- ------------------------------------------------------------

ALTER TABLE public.auth_email_otp_deliveries
ALTER COLUMN code_digest
DROP NOT NULL,
ALTER COLUMN encryption_key_id
DROP NOT NULL,
ALTER COLUMN code_nonce
DROP NOT NULL,
ALTER COLUMN code_ciphertext
DROP NOT NULL;

-- ------------------------------------------------------------
-- 3. CLEAN EXISTING TERMINAL DELIVERY RECORDS
-- ------------------------------------------------------------

-- Existing SENT and CANCELLED records are terminal.
-- Their staged digest and encrypted OTP are no longer required.

UPDATE public.auth_email_otp_deliveries
SET
    code_digest = NULL,
    encryption_key_id = NULL,
    code_nonce = NULL,
    code_ciphertext = NULL
WHERE
    status IN ('SENT', 'CANCELLED');

-- ------------------------------------------------------------
-- 4. PAYLOAD STATE CONSTRAINT
-- ------------------------------------------------------------

ALTER TABLE public.auth_email_otp_deliveries
ADD CONSTRAINT auth_email_otp_delivery_payload_state_chk CHECK (
    (
        status IN (
            'QUEUED',
            'PROCESSING',
            'FAILED'
        )
        AND code_digest IS NOT NULL
        AND OCTET_LENGTH(code_digest) = 32
        AND encryption_key_id IS NOT NULL
        AND encryption_key_id <> ''
        AND encryption_key_id = BTRIM(encryption_key_id)
        AND code_nonce IS NOT NULL
        AND OCTET_LENGTH(code_nonce) = 12
        AND code_ciphertext IS NOT NULL
        AND OCTET_LENGTH(code_ciphertext) BETWEEN 22 AND 512
    )
    OR (
        status IN ('SENT', 'CANCELLED')
        AND code_digest IS NULL
        AND encryption_key_id IS NULL
        AND code_nonce IS NULL
        AND code_ciphertext IS NULL
    )
);

-- ------------------------------------------------------------
-- 5. TERMINAL PAYLOAD CLEANUP FUNCTION
-- ------------------------------------------------------------

CREATE FUNCTION public.clear_auth_email_otp_terminal_payload()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path = pg_catalog, public
AS $function$
BEGIN
    IF NEW.status IN (
        'SENT',
        'CANCELLED'
    ) THEN
        NEW.code_digest := NULL;
        NEW.encryption_key_id := NULL;
        NEW.code_nonce := NULL;
        NEW.code_ciphertext := NULL;
    END IF;

    RETURN NEW;
END;
$function$;

-- ------------------------------------------------------------
-- 6. TERMINAL PAYLOAD CLEANUP TRIGGER
-- ------------------------------------------------------------

CREATE TRIGGER auth_email_otp_delivery_payload_cleanup
BEFORE INSERT OR UPDATE
ON public.auth_email_otp_deliveries
FOR EACH ROW
EXECUTE FUNCTION public.clear_auth_email_otp_terminal_payload();

-- ------------------------------------------------------------
-- 7. DOCUMENTATION
-- ------------------------------------------------------------

COMMENT ON CONSTRAINT auth_email_otp_delivery_payload_state_chk ON public.auth_email_otp_deliveries IS 'QUEUED, PROCESSING and FAILED retain encrypted OTP payloads for delivery or explicit retry. SENT and CANCELLED records must erase staged digest and encrypted payload.';

COMMENT ON FUNCTION public.clear_auth_email_otp_terminal_payload () IS 'Automatically removes staged OTP digest and encrypted payload when an outbox delivery becomes SENT or CANCELLED.';

COMMIT;