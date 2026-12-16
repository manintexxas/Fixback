BEGIN;

DELETE FROM public.user_experience_fixture_runs
WHERE scenario = 'SET_LEVEL';

DROP TABLE IF EXISTS public.user_experience_level_fixtures;

ALTER TABLE public.user_experience_fixture_runs
    DROP CONSTRAINT IF EXISTS user_experience_fixture_runs_scenario_chk;

ALTER TABLE public.user_experience_fixture_runs
    ADD CONSTRAINT user_experience_fixture_runs_scenario_chk
    CHECK (scenario IN ('PHOTO_POST', 'CONNECT_POINT', 'MAP_CONTRIBUTOR'));

COMMIT;
