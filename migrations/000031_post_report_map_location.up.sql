BEGIN;

ALTER TABLE public.posts
    ADD COLUMN location_geog GEOGRAPHY(POINT, 4326) NULL,
    ADD COLUMN location_label VARCHAR(160) NULL;

ALTER TABLE public.posts
    ADD CONSTRAINT posts_location_label_requires_point_chk
        CHECK (location_geog IS NOT NULL OR location_label IS NULL);

CREATE INDEX posts_location_geog_gix
    ON public.posts USING GIST (location_geog)
    WHERE location_geog IS NOT NULL
      AND status = 'PUBLISHED';

COMMENT ON COLUMN public.posts.location_geog IS
    'Optional user-attached report location. Captured once on explicit action; never populated by background tracking.';
COMMENT ON COLUMN public.posts.location_label IS
    'Optional user-entered place label attached to the report location.';

COMMIT;
