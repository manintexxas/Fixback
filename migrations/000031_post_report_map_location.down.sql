BEGIN;

DROP INDEX IF EXISTS public.posts_location_geog_gix;
ALTER TABLE public.posts
    DROP CONSTRAINT IF EXISTS posts_location_label_requires_point_chk,
    DROP COLUMN IF EXISTS location_label,
    DROP COLUMN IF EXISTS location_geog;

COMMIT;
