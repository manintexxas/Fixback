BEGIN;

-- ============================================================
-- MIGRATION 000009
-- USERS USERNAME INTEGRITY
--
-- Requirements:
--   - public.users must exist.
--   - Migration 000008 must be applied.
--   - Username must already be lowercase.
--
-- Changes:
--   1. Add username change history timestamp.
--   2. Create canonical active username unique index.
--   3. Remove redundant legacy username indexes.
-- ============================================================

-- ============================================================
-- 1. PRE-FLIGHT VALIDATION
-- ============================================================

DO $$
BEGIN
    IF TO_REGCLASS('public.users') IS NULL THEN
        RAISE EXCEPTION
            'Migration 000009: public.users does not exist';
    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM pg_constraint
        WHERE conrelid = 'public.users'::regclass
          AND conname = 'users_username_lowercase_chk'
          AND contype = 'c'
          AND convalidated = TRUE
    ) THEN
        RAISE EXCEPTION
            'Migration 000009: validated lowercase constraint is required';
    END IF;

    IF EXISTS (
        SELECT 1
        FROM public.users
        WHERE username COLLATE "C"
           <> LOWER(username COLLATE "C")
    ) THEN
        RAISE EXCEPTION
            'Migration 000009: uppercase usernames detected';
    END IF;
END $$;

-- ============================================================
-- 2. ADD USERNAME CHANGE HISTORY
-- ============================================================

ALTER TABLE public.users
ADD COLUMN IF NOT EXISTS username_last_changed_at TIMESTAMPTZ NULL;

COMMENT ON COLUMN public.users.username_last_changed_at IS 'Timestamp of the most recent successful username change. NULL means no timestamp is recorded. Initial account registration must leave this value NULL.';

COMMENT ON COLUMN public.users.username IS 'Canonical lowercase username. Application normalization produces lowercase values and database constraints enforce lowercase storage.';

-- ============================================================
-- 3. CREATE CANONICAL ACTIVE USERNAME INDEX
-- ============================================================

CREATE UNIQUE INDEX IF NOT EXISTS users_username_active_uq ON public.users (username COLLATE "C")
WHERE
    deleted_at IS NULL;

-- ============================================================
-- 4. VALIDATE NEW INDEX
-- ============================================================

DO $$
DECLARE
    v_valid BOOLEAN;
    v_definition TEXT;
    v_predicate TEXT;
BEGIN

    SELECT
        i.indisunique
            AND i.indisvalid
            AND i.indisready,

        pg_get_indexdef(i.indexrelid),

        pg_get_expr(i.indpred, i.indrelid)

    INTO
        v_valid,
        v_definition,
        v_predicate

    FROM pg_index i

    JOIN pg_class idx
        ON idx.oid = i.indexrelid

    WHERE i.indrelid = 'public.users'::regclass
      AND idx.relname = 'users_username_active_uq';

    IF NOT FOUND THEN
        RAISE EXCEPTION
            'Migration 000009: canonical username index not found';
    END IF;

    IF NOT v_valid THEN
        RAISE EXCEPTION
            'Migration 000009: canonical username index is invalid';
    END IF;

    IF v_definition NOT ILIKE '%username COLLATE "C"%'
       OR v_definition ILIKE '%lower(%'
    THEN
        RAISE EXCEPTION
            'Migration 000009: unexpected username index definition';
    END IF;

    IF REPLACE(
        REPLACE(
            REPLACE(
                LOWER(v_predicate),
                ' ',
                ''
            ),
            '(',
            ''
        ),
        ')',
        ''
    ) <> 'deleted_atisnull'
    THEN
        RAISE EXCEPTION
            'Migration 000009: unexpected username index predicate';
    END IF;

END $$;

-- ============================================================
-- 5. REMOVE LEGACY USERNAME INDEXES
-- ============================================================
DROP INDEX IF EXISTS public.users_username_ci_active_uq;

DROP INDEX IF EXISTS public.users_username_active_ci_uidx;

-- ============================================================
-- 6. FINAL VALIDATION
-- ============================================================
DO $$
BEGIN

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
            'Migration 000009: final username index validation failed';
    END IF;

    IF EXISTS (
        SELECT 1
        FROM pg_indexes
        WHERE schemaname = 'public'
          AND tablename = 'users'
          AND indexname IN (
              'users_username_ci_active_uq',
              'users_username_active_ci_uidx'
          )
    ) THEN
        RAISE EXCEPTION
            'Migration 000009: legacy username indexes still exist';
    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM information_schema.columns
        WHERE table_schema = 'public'
          AND table_name = 'users'
          AND column_name = 'username_last_changed_at'
          AND data_type = 'timestamp with time zone'
          AND is_nullable = 'YES'
    ) THEN
        RAISE EXCEPTION
            'Migration 000009: username change timestamp validation failed';
    END IF;

END $$;

COMMIT;