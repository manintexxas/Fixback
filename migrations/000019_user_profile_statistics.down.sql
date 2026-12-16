BEGIN;

DROP TRIGGER IF EXISTS users_initialize_profile_statistics ON public.users;
DROP FUNCTION IF EXISTS public.initialize_user_profile_statistics();

DROP TABLE IF EXISTS public.user_profile_season_statistics;
DROP TABLE IF EXISTS public.user_profile_statistics;

COMMIT;
