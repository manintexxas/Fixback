-- Active: 1796614802250@@127.0.0.1@5432@fixback_app

CREATE UNIQUE INDEX users_username_active_ci_uidx ON public.users (LOWER(username COLLATE "C"))
WHERE
    deleted_at IS NULL;