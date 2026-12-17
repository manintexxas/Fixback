BEGIN;

DROP TABLE IF EXISTS public.post_media;

DROP INDEX IF EXISTS public.posts_feed_published_idx;
DROP INDEX IF EXISTS public.posts_one_active_identical_report_uq;

ALTER TABLE public.posts
    DROP CONSTRAINT IF EXISTS posts_published_content_chk,
    DROP CONSTRAINT IF EXISTS posts_report_status_chk,
    DROP CONSTRAINT IF EXISTS posts_duplicate_signature_chk,
    DROP CONSTRAINT IF EXISTS posts_civic_category_length_chk,
    DROP CONSTRAINT IF EXISTS posts_desc_display_length_chk,
    DROP CONSTRAINT IF EXISTS posts_title_display_length_chk,
    DROP COLUMN IF EXISTS report_status,
    DROP COLUMN IF EXISTS duplicate_signature,
    DROP COLUMN IF EXISTS civic_category,
    DROP COLUMN IF EXISTS desc_display,
    DROP COLUMN IF EXISTS title_display;

COMMIT;
