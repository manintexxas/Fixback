-- Active: 1796614802250@@127.0.0.1@5432@fixback_app
-- Normalize existing usernames before enforcing canonical format.
UPDATE public.users
SET
    username = LOWER(username COLLATE "C")
WHERE
    username COLLATE "C" <> LOWER(username COLLATE "C");

-- Enforce lowercase username storage.
ALTER TABLE public.users
ADD CONSTRAINT users_username_lowercase_chk CHECK (
    username COLLATE "C" = LOWER(username COLLATE "C")
);