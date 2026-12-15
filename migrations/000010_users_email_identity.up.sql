BEGIN;

-- ============================================================
-- MIGRATION 000010: USERS EMAIL IDENTITY
--
-- Requirements:
--   Migration 000008 and 000009 must already be applied.
--
-- Rules:
--   - Email is stored in canonical lowercase.
--   - Email must be verified before account association.
--   - Active accounts cannot share the same email.
--   - Soft-deleted accounts release their email.
-- ============================================================

-- ============================================================
-- 1. PRE-FLIGHT VALIDATION
-- ============================================================

DO $$
BEGIN
    IF TO_REGCLASS('public.users') IS NULL THEN
        RAISE EXCEPTION
            'Migration 000010: public.users does not exist';
    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM pg_constraint
        WHERE conrelid = 'public.users'::regclass
          AND conname = 'users_username_lowercase_chk'
          AND contype = 'c'
          AND convalidated
    ) THEN
        RAISE EXCEPTION
            'Migration 000010: username lowercase constraint is required';
    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM information_schema.columns
        WHERE table_schema = 'public'
          AND table_name = 'users'
          AND column_name = 'username_last_changed_at'
          AND data_type = 'timestamp with time zone'
    ) THEN
        RAISE EXCEPTION
            'Migration 000010: migration 000009 is required';
    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM pg_index i
        JOIN pg_class idx
            ON idx.oid = i.indexrelid
        WHERE i.indrelid = 'public.users'::regclass
          AND idx.relname = 'users_username_active_uq'
          AND i.indisunique
          AND i.indisvalid
          AND i.indisready
    ) THEN
        RAISE EXCEPTION
            'Migration 000010: username unique index is required';
    END IF;
END $$;

-- ============================================================
-- 2. ADD EMAIL COLUMNS
-- ============================================================

ALTER TABLE public.users
ADD COLUMN IF NOT EXISTS email TEXT NULL,
ADD COLUMN IF NOT EXISTS email_verified_at TIMESTAMPTZ NULL;

-- ============================================================
-- 3. EMAIL INTEGRITY CONSTRAINT
-- ============================================================

DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1
        FROM pg_constraint
        WHERE conrelid = 'public.users'::regclass
          AND conname = 'users_email_integrity_chk'
    ) THEN
        ALTER TABLE public.users
            ADD CONSTRAINT users_email_integrity_chk
            CHECK (
                email IS NULL
                OR (
                    email <> ''
                    AND email = BTRIM(email)
                    AND CHAR_LENGTH(email) <= 254
                )
            );
    END IF;
END $$;

-- ============================================================
-- 4. EMAIL LOWERCASE CONSTRAINT
-- ============================================================

DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1
        FROM pg_constraint
        WHERE conrelid = 'public.users'::regclass
          AND conname = 'users_email_lowercase_chk'
    ) THEN
        ALTER TABLE public.users
            ADD CONSTRAINT users_email_lowercase_chk
            CHECK (
                email IS NULL
                OR email COLLATE "C" = LOWER(email COLLATE "C")
            );
    END IF;
END $$;

-- ============================================================
-- 5. EMAIL VERIFICATION PAIR CONSTRAINT
-- ============================================================

DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1
        FROM pg_constraint
        WHERE conrelid = 'public.users'::regclass
          AND conname = 'users_email_verification_pair_chk'
    ) THEN
        ALTER TABLE public.users
            ADD CONSTRAINT users_email_verification_pair_chk
            CHECK (
                (
                    email IS NULL
                    AND email_verified_at IS NULL
                )
                OR
                (
                    email IS NOT NULL
                    AND email_verified_at IS NOT NULL
                )
            );
    END IF;
END $$;

-- ============================================================
-- 6. CANONICAL EMAIL UNIQUE INDEX
-- ============================================================

CREATE UNIQUE INDEX IF NOT EXISTS users_email_active_uq ON public.users (email COLLATE "C")
WHERE
    deleted_at IS NULL
    AND email IS NOT NULL;

-- ============================================================
-- 7. DOCUMENTATION
-- ============================================================

COMMENT ON COLUMN public.users.email IS 'Primary verified email identity stored in canonical lowercase. NULL means no verified email is linked.';

COMMENT ON COLUMN public.users.email_verified_at IS 'Timestamp when ownership of the primary email was successfully verified.';

COMMENT ON CONSTRAINT users_email_integrity_chk ON public.users IS 'Email must not be empty, contain surrounding whitespace, or exceed 254 characters.';

COMMENT ON CONSTRAINT users_email_lowercase_chk ON public.users IS 'Email must be stored in canonical lowercase.';

COMMENT ON CONSTRAINT users_email_verification_pair_chk ON public.users IS 'Email and verification timestamp must either both be NULL or both be populated.';

COMMENT ON INDEX public.users_email_active_uq IS 'Unique canonical lowercase email for non-soft-deleted accounts using C collation.';

-- ============================================================
-- 8. FINAL VALIDATION
-- ============================================================

DO $$
DECLARE
    v_index_valid BOOLEAN;
    v_email_integrity_valid BOOLEAN;
    v_email_lowercase_valid BOOLEAN;
    v_verification_pair_valid BOOLEAN;
BEGIN

    SELECT
        i.indisunique
        AND i.indisvalid
        AND i.indisready
    INTO v_index_valid
    FROM pg_index i
    JOIN pg_class idx
        ON idx.oid = i.indexrelid
    WHERE i.indrelid = 'public.users'::regclass
      AND idx.relname = 'users_email_active_uq';

    IF NOT FOUND OR NOT v_index_valid THEN
        RAISE EXCEPTION
            'Migration 000010: email unique index validation failed';
    END IF;


    SELECT convalidated
    INTO v_email_integrity_valid
    FROM pg_constraint
    WHERE conrelid = 'public.users'::regclass
      AND conname = 'users_email_integrity_chk'
      AND contype = 'c';

    IF NOT FOUND OR NOT v_email_integrity_valid THEN
        RAISE EXCEPTION
            'Migration 000010: email integrity validation failed';
    END IF;


    SELECT convalidated
    INTO v_email_lowercase_valid
    FROM pg_constraint
    WHERE conrelid = 'public.users'::regclass
      AND conname = 'users_email_lowercase_chk'
      AND contype = 'c';

    IF NOT FOUND OR NOT v_email_lowercase_valid THEN
        RAISE EXCEPTION
            'Migration 000010: email lowercase validation failed';
    END IF;


    SELECT convalidated
    INTO v_verification_pair_valid
    FROM pg_constraint
    WHERE conrelid = 'public.users'::regclass
      AND conname = 'users_email_verification_pair_chk'
      AND contype = 'c';

    IF NOT FOUND OR NOT v_verification_pair_valid THEN
        RAISE EXCEPTION
            'Migration 000010: email verification validation failed';
    END IF;

END $$;

COMMIT;