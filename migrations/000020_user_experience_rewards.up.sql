BEGIN;

CREATE TABLE public.user_experience_fixture_runs (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    created_by_user_id UUID NOT NULL
        REFERENCES public.users(id) ON DELETE CASCADE,
    scenario VARCHAR(32) NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT user_experience_fixture_runs_scenario_chk
        CHECK (scenario IN ('PHOTO_POST', 'CONNECT_POINT', 'MAP_CONTRIBUTOR'))
);

CREATE TABLE public.user_experience_rewards (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id UUID NOT NULL
        REFERENCES public.users(id) ON DELETE CASCADE,
    activity_type VARCHAR(32) NOT NULL,
    source_key VARCHAR(160) NOT NULL,
    reward_exp BIGINT NOT NULL,
    reward_status VARCHAR(24) NOT NULL,
    earned_on DATE NOT NULL,
    level_before BIGINT NOT NULL,
    level_after BIGINT NOT NULL,
    fixture_run_id UUID NULL
        REFERENCES public.user_experience_fixture_runs(id) ON DELETE CASCADE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT user_experience_rewards_activity_chk
        CHECK (activity_type IN ('PHOTO_POST', 'CONNECT_POINT', 'MAP_CONTRIBUTOR')),
    CONSTRAINT user_experience_rewards_source_chk
        CHECK (source_key <> '' AND BTRIM(source_key) = source_key),
    CONSTRAINT user_experience_rewards_exp_chk
        CHECK (reward_exp >= 0),
    CONSTRAINT user_experience_rewards_status_chk
        CHECK (
            (reward_status = 'GRANTED' AND reward_exp > 0)
            OR
            (reward_status = 'DAILY_CAP_REACHED' AND reward_exp = 0)
        ),
    CONSTRAINT user_experience_rewards_level_chk
        CHECK (level_before >= 1 AND level_after >= level_before),
    CONSTRAINT user_experience_rewards_idempotency_uq
        UNIQUE (user_id, activity_type, source_key)
);

CREATE INDEX user_experience_rewards_daily_cap_idx
    ON public.user_experience_rewards (user_id, activity_type, earned_on)
    WHERE reward_status = 'GRANTED';

CREATE INDEX user_experience_rewards_fixture_run_idx
    ON public.user_experience_rewards (fixture_run_id)
    WHERE fixture_run_id IS NOT NULL;

CREATE INDEX user_experience_rewards_recent_idx
    ON public.user_experience_rewards (user_id, created_at DESC)
    WHERE reward_status = 'GRANTED';

CREATE TABLE public.user_experience_notifications (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id UUID NOT NULL
        REFERENCES public.users(id) ON DELETE CASCADE,
    reward_id UUID NOT NULL UNIQUE
        REFERENCES public.user_experience_rewards(id) ON DELETE CASCADE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    read_at TIMESTAMPTZ NULL
);

CREATE INDEX user_experience_notifications_inbox_idx
    ON public.user_experience_notifications (user_id, created_at DESC);

COMMENT ON TABLE public.user_experience_rewards IS
    'Authoritative EXP reward ledger. Lifetime EXP and Level are derived from granted ledger entries.';
COMMENT ON COLUMN public.user_experience_rewards.source_key IS
    'Stable source identity used for one-time reward idempotency. Connect Point uses a canonical user-pair key.';
COMMENT ON COLUMN public.user_experience_rewards.earned_on IS
    'Daily cap bucket date in Asia/Jakarta, assigned by the trusted backend clock.';
COMMENT ON COLUMN public.user_experience_rewards.fixture_run_id IS
    'Development fixture ownership. Deleting a fixture run removes only its reward and notification records.';
COMMENT ON TABLE public.user_experience_notifications IS
    'Persistent in-app notifications created atomically with granted EXP rewards.';

COMMIT;
