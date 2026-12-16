BEGIN;

-- Cumulative values rendered by the four Profile statistic cards.
-- These counters never reset at a monthly Season boundary.
CREATE TABLE public.user_profile_statistics (
    user_id UUID PRIMARY KEY
        REFERENCES public.users(id) ON DELETE CASCADE,
    posts_count BIGINT NOT NULL DEFAULT 0,
    contributions_count BIGINT NOT NULL DEFAULT 0,
    connections_count BIGINT NOT NULL DEFAULT 0,
    impact_count BIGINT NOT NULL DEFAULT 0,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT user_profile_statistics_posts_nonnegative_chk
        CHECK (posts_count >= 0),
    CONSTRAINT user_profile_statistics_contributions_nonnegative_chk
        CHECK (contributions_count >= 0),
    CONSTRAINT user_profile_statistics_connections_nonnegative_chk
        CHECK (connections_count >= 0),
    CONSTRAINT user_profile_statistics_impact_nonnegative_chk
        CHECK (impact_count >= 0)
);

COMMENT ON TABLE public.user_profile_statistics IS
    'Per-user cumulative Profile counters. Counts do not reset when a Season changes.';
COMMENT ON COLUMN public.user_profile_statistics.user_id IS
    'Stable account identity. Username changes do not affect this relationship.';

-- Season activity and its prorated comparison baseline are stored separately
-- from the cumulative values displayed as the four main statistic numbers.
CREATE TABLE public.user_profile_season_statistics (
    user_id UUID NOT NULL
        REFERENCES public.users(id) ON DELETE CASCADE,
    season_start DATE NOT NULL,
    posts_actual BIGINT NOT NULL DEFAULT 0,
    posts_baseline NUMERIC(20, 4) NULL,
    contributions_actual BIGINT NOT NULL DEFAULT 0,
    contributions_baseline NUMERIC(20, 4) NULL,
    connections_actual BIGINT NOT NULL DEFAULT 0,
    connections_baseline NUMERIC(20, 4) NULL,
    impact_actual BIGINT NOT NULL DEFAULT 0,
    impact_baseline NUMERIC(20, 4) NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT user_profile_season_statistics_pk
        PRIMARY KEY (user_id, season_start),
    CONSTRAINT user_profile_season_statistics_start_chk
        CHECK (EXTRACT(DAY FROM season_start) = 1),
    CONSTRAINT user_profile_season_posts_actual_chk
        CHECK (posts_actual >= 0),
    CONSTRAINT user_profile_season_posts_baseline_chk
        CHECK (posts_baseline IS NULL OR posts_baseline >= 0),
    CONSTRAINT user_profile_season_contributions_actual_chk
        CHECK (contributions_actual >= 0),
    CONSTRAINT user_profile_season_contributions_baseline_chk
        CHECK (contributions_baseline IS NULL OR contributions_baseline >= 0),
    CONSTRAINT user_profile_season_connections_actual_chk
        CHECK (connections_actual >= 0),
    CONSTRAINT user_profile_season_connections_baseline_chk
        CHECK (connections_baseline IS NULL OR connections_baseline >= 0),
    CONSTRAINT user_profile_season_impact_actual_chk
        CHECK (impact_actual >= 0),
    CONSTRAINT user_profile_season_impact_baseline_chk
        CHECK (impact_baseline IS NULL OR impact_baseline >= 0)
);

COMMENT ON TABLE public.user_profile_season_statistics IS
    'Per-user monthly Season activity and hidden prorated baseline. Separate from cumulative Profile counters.';
COMMENT ON COLUMN public.user_profile_season_statistics.season_start IS
    'First calendar day of the Season in Asia/Jakarta.';
COMMENT ON COLUMN public.user_profile_season_statistics.posts_baseline IS
    'Nullable prorated baseline from the previous Season; NULL means no valid comparison yet.';

-- Initialize statistics for every existing and newly registered account.
CREATE OR REPLACE FUNCTION public.initialize_user_profile_statistics()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $function$
DECLARE
    current_season_start DATE;
BEGIN
    current_season_start :=
        DATE_TRUNC('month', CURRENT_TIMESTAMP AT TIME ZONE 'Asia/Jakarta')::date;

    INSERT INTO public.user_profile_statistics (user_id)
    VALUES (NEW.id)
    ON CONFLICT (user_id) DO NOTHING;

    INSERT INTO public.user_profile_season_statistics (
        user_id,
        season_start
    )
    VALUES (
        NEW.id,
        current_season_start
    )
    ON CONFLICT (user_id, season_start) DO NOTHING;

    RETURN NEW;
END;
$function$;

CREATE TRIGGER users_initialize_profile_statistics
AFTER INSERT ON public.users
FOR EACH ROW
EXECUTE FUNCTION public.initialize_user_profile_statistics();

-- Backfill accounts that existed before this migration.
INSERT INTO public.user_profile_statistics (user_id)
SELECT id
FROM public.users
ON CONFLICT (user_id) DO NOTHING;

INSERT INTO public.user_profile_season_statistics (user_id, season_start)
SELECT
    id,
    DATE_TRUNC('month', CURRENT_TIMESTAMP AT TIME ZONE 'Asia/Jakarta')::date
FROM public.users
ON CONFLICT (user_id, season_start) DO NOTHING;

COMMIT;
