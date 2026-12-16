BEGIN;

ALTER TABLE public.users
    ADD COLUMN profile_location_changed_at TIMESTAMPTZ NULL;

COMMENT ON COLUMN public.users.profile_location_changed_at IS
    'Server-authoritative timestamp of the last changed profile location label. Another change is allowed after 336 elapsed hours.';

COMMIT;
