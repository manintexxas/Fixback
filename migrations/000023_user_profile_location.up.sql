BEGIN;

ALTER TABLE public.users
    ADD COLUMN profile_location TEXT NULL;

ALTER TABLE public.users
    ADD CONSTRAINT users_profile_location_length_chk
    CHECK (
        profile_location IS NULL
        OR CHAR_LENGTH(profile_location) <= 80
    );

COMMENT ON COLUMN public.users.profile_location IS
    'User-selected display label for their Profile. Stores no device coordinates and does not imply location permission or tracking.';

COMMIT;
