BEGIN;

-- ============================================================
-- MIGRATION 000013
-- REGISTRATION GRANT DIGEST NULLABILITY
--
-- Purpose:
--   Allow grant_digest to become NULL after consumption,
--   expiration or revocation.
--
-- Fix:
--   Previous migration declared grant_digest NOT NULL,
--   contradicting the grant lifecycle constraint.
-- ============================================================

DO $$
BEGIN
    IF TO_REGCLASS('public.auth_registration_grants') IS NULL THEN
        RAISE EXCEPTION
            'Migration 000013: registration grant table does not exist';
    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM information_schema.columns
        WHERE table_schema = 'public'
          AND table_name = 'auth_registration_grants'
          AND column_name = 'grant_digest'
          AND data_type = 'bytea'
    ) THEN
        RAISE EXCEPTION
            'Migration 000013: grant_digest column does not exist';
    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM pg_constraint
        WHERE conrelid =
            'public.auth_registration_grants'::regclass
          AND conname = 'auth_registration_grants_state_chk'
          AND convalidated
    ) THEN
        RAISE EXCEPTION
            'Migration 000013: grant lifecycle constraint is required';
    END IF;
END $$;

ALTER TABLE public.auth_registration_grants
ALTER COLUMN grant_digest
DROP NOT NULL;

-- ============================================================
-- VALIDATION
-- ============================================================

DO $$
DECLARE
    v_nullable BOOLEAN;
BEGIN
    SELECT is_nullable = 'YES'
    INTO v_nullable
    FROM information_schema.columns
    WHERE table_schema = 'public'
      AND table_name = 'auth_registration_grants'
      AND column_name = 'grant_digest';

    IF NOT FOUND OR NOT v_nullable THEN
        RAISE EXCEPTION
            'Migration 000013: grant_digest must be nullable';
    END IF;
END $$;

COMMIT;