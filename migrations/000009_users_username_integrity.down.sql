BEGIN;

-- ============================================================
-- ROLLBACK MIGRATION 000009
--
-- WARNING:
-- Removing username_last_changed_at permanently deletes
-- the recorded username change history.
-- ============================================================

-- Restore legacy index from migration 000003.

CREATE UNIQUE INDEX IF NOT EXISTS users_username_ci_active_uq ON public.users ((LOWER(username COLLATE "C")))
WHERE
    deleted_at IS NULL;

COMMENT ON INDEX public.users_username_ci_active_uq IS 'Case-insensitive uniqueness for non-deleted usernames; uses C collation for predictable ASCII folding.';

-- Restore legacy index from migration 000006.

CREATE UNIQUE INDEX IF NOT EXISTS users_username_active_ci_uidx ON public.users (LOWER(username COLLATE "C"))
WHERE
    deleted_at IS NULL;

-- Remove new canonical index.

DROP INDEX IF EXISTS public.users_username_active_uq;

-- Remove username change history.

ALTER TABLE public.users
DROP COLUMN IF EXISTS username_last_changed_at;

COMMIT;