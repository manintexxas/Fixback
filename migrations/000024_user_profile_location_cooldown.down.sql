BEGIN;

ALTER TABLE public.users
    DROP COLUMN IF EXISTS profile_location_changed_at;

COMMIT;
