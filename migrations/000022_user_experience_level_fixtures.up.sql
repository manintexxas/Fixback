BEGIN;

ALTER TABLE public.user_experience_fixture_runs
    DROP CONSTRAINT IF EXISTS user_experience_fixture_runs_scenario_chk;

ALTER TABLE public.user_experience_fixture_runs
    ADD CONSTRAINT user_experience_fixture_runs_scenario_chk
    CHECK (scenario IN ('PHOTO_POST', 'CONNECT_POINT', 'MAP_CONTRIBUTOR', 'SET_LEVEL'));

CREATE TABLE public.user_experience_level_fixtures (
    fixture_run_id UUID PRIMARY KEY
        REFERENCES public.user_experience_fixture_runs(id) ON DELETE CASCADE,
    user_id UUID NOT NULL UNIQUE
        REFERENCES public.users(id) ON DELETE CASCADE,
    target_level BIGINT NOT NULL
        CHECK (target_level BETWEEN 1 AND 100),
    total_exp_override BIGINT NOT NULL
        CHECK (total_exp_override >= 0),
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);

COMMENT ON TABLE public.user_experience_level_fixtures IS
    'Development-only reversible override for the authenticated account EXP snapshot. It is not part of the reward ledger.';

COMMIT;
