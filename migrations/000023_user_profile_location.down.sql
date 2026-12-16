BEGIN;

ALTER TABLE public.users
    DROP CONSTRAINT IF EXISTS users_profile_location_length_chk;

ALTER TABLE public.users
    DROP COLUMN IF EXISTS profile_location;

COMMIT;
