BEGIN;

ALTER TABLE public.users
    ADD COLUMN profile_photo_changed_at TIMESTAMPTZ NULL;

COMMENT ON COLUMN public.users.profile_photo_changed_at IS
    'Server-authoritative timestamp of the last profile photo change. A new change is allowed after 336 elapsed hours.';

COMMIT;
