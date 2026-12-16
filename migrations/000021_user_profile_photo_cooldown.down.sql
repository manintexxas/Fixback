BEGIN;

ALTER TABLE public.users
    DROP COLUMN IF EXISTS profile_photo_changed_at;

COMMIT;
