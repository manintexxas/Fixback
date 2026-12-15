BEGIN;

-- ============================================================
-- MIGRATION 000016 DOWN
--
-- A rollback is possible only when no delivery payload has
-- already been erased.
--
-- Do not fabricate replacement OTP payloads.
-- ============================================================

-- ------------------------------------------------------------
-- 1. ROLLBACK SAFETY CHECK
-- ------------------------------------------------------------

DO $rollback_check$
BEGIN
    IF TO_REGCLASS(
        'public.auth_email_otp_deliveries'
    ) IS NULL THEN
        RAISE EXCEPTION
            'Rollback 000016: auth_email_otp_deliveries does not exist';
    END IF;

    IF EXISTS (
        SELECT 1
        FROM public.auth_email_otp_deliveries
        WHERE
            code_digest IS NULL
            OR encryption_key_id IS NULL
            OR code_nonce IS NULL
            OR code_ciphertext IS NULL
    ) THEN
        RAISE EXCEPTION
            'Rollback 000016 blocked: terminal delivery payloads have been erased. Restoring NOT NULL would require fabricating or recovering deleted sensitive data.';
    END IF;
END
$rollback_check$;

-- ------------------------------------------------------------
-- 2. REMOVE CLEANUP TRIGGER
-- ------------------------------------------------------------

DROP TRIGGER auth_email_otp_delivery_payload_cleanup ON public.auth_email_otp_deliveries;

-- ------------------------------------------------------------
-- 3. REMOVE CLEANUP FUNCTION
-- ------------------------------------------------------------

DROP FUNCTION public.clear_auth_email_otp_terminal_payload ();

-- ------------------------------------------------------------
-- 4. REMOVE PAYLOAD STATE CONSTRAINT
-- ------------------------------------------------------------

ALTER TABLE public.auth_email_otp_deliveries
DROP CONSTRAINT auth_email_otp_delivery_payload_state_chk;

-- ------------------------------------------------------------
-- 5. RESTORE ORIGINAL NOT NULL REQUIREMENTS
-- ------------------------------------------------------------

ALTER TABLE public.auth_email_otp_deliveries
ALTER COLUMN code_digest
SET NOT NULL,
ALTER COLUMN encryption_key_id
SET NOT NULL,
ALTER COLUMN code_nonce
SET NOT NULL,
ALTER COLUMN code_ciphertext
SET NOT NULL;

COMMIT;