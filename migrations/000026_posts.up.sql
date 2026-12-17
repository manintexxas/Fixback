BEGIN;

CREATE TABLE public.posts (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    author_id UUID NOT NULL
        REFERENCES public.users(id) ON DELETE RESTRICT,
    client_request_id VARCHAR(128) NOT NULL,
    body TEXT NULL,
    status TEXT NOT NULL DEFAULT 'DRAFT',
    created_at TIMESTAMPTZ NOT NULL DEFAULT clock_timestamp(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT clock_timestamp(),
    published_at TIMESTAMPTZ NULL,

    CONSTRAINT posts_client_request_id_length_chk
        CHECK (
            char_length(client_request_id) BETWEEN 8 AND 128
            AND client_request_id = btrim(client_request_id)
        ),
    CONSTRAINT posts_body_length_chk
        CHECK (body IS NULL OR char_length(body) <= 4000),
    CONSTRAINT posts_status_chk
        CHECK (
            status IN (
                'DRAFT',
                'MEDIA_PENDING',
                'PROCESSING',
                'PUBLISHED',
                'SOFT_REJECTED',
                'REJECTED',
                'ARCHIVED'
            )
        ),
    CONSTRAINT posts_published_at_chk
        CHECK (status <> 'PUBLISHED' OR published_at IS NOT NULL)
);

CREATE UNIQUE INDEX posts_author_client_request_uq
    ON public.posts (author_id, client_request_id);

CREATE INDEX posts_author_created_at_idx
    ON public.posts (author_id, created_at DESC, id DESC)
    WHERE status NOT IN ('REJECTED', 'ARCHIVED');

COMMENT ON TABLE public.posts IS
    'Post lifecycle root. New entries begin as DRAFT; media evidence, validation, publication, and feed reads are separate future stages.';
COMMENT ON COLUMN public.posts.client_request_id IS
    'Client-generated idempotency key scoped to the author, used to make draft creation retries safe.';
COMMENT ON COLUMN public.posts.body IS
    'Optional post text. Image-only drafts may leave this NULL.';
COMMENT ON COLUMN public.posts.status IS
    'Lifecycle state. A draft is not public and does not increment profile statistics.';

COMMIT;
