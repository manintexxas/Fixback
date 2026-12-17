BEGIN;

CREATE TABLE public.user_notifications (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    recipient_user_id UUID NOT NULL
        REFERENCES public.users(id) ON DELETE CASCADE,
    actor_user_id UUID NULL
        REFERENCES public.users(id) ON DELETE SET NULL,
    event_type VARCHAR(48) NOT NULL,
    category VARCHAR(12) NOT NULL,
    resource_type VARCHAR(48) NULL,
    resource_id VARCHAR(160) NULL,
    idempotency_key VARCHAR(220) NOT NULL,
    payload JSONB NOT NULL DEFAULT '{}'::jsonb,
    fixture_run_id UUID NULL
        REFERENCES public.user_experience_fixture_runs(id) ON DELETE CASCADE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT clock_timestamp(),
    read_at TIMESTAMPTZ NULL,

    CONSTRAINT user_notifications_category_chk
        CHECK (category IN ('SOCIAL', 'SYSTEM')),
    CONSTRAINT user_notifications_event_type_chk
        CHECK (event_type IN (
            'CONNECTION_REQUESTED',
            'CONNECTION_ACCEPTED',
            'POST_LIKED',
            'POST_COMMENTED',
            'POST_SHARED',
            'MENTIONED',
            'POST_PUBLISHED',
            'POST_UPLOAD_FAILED',
            'USERNAME_CHANGED',
            'USERNAME_CHANGE_AVAILABLE',
            'PASSWORD_CHANGED',
            'PROFILE_UPDATED',
            'PROFILE_PHOTO_UPDATED',
            'PROFILE_LOCATION_UPDATED',
            'EXP_REWARDED'
        )),
    CONSTRAINT user_notifications_idempotency_chk
        CHECK (
            idempotency_key <> ''
            AND idempotency_key = btrim(idempotency_key)
        ),
    CONSTRAINT user_notifications_event_category_chk
        CHECK (
            (
                event_type IN (
                    'CONNECTION_REQUESTED',
                    'CONNECTION_ACCEPTED',
                    'POST_LIKED',
                    'POST_COMMENTED',
                    'POST_SHARED',
                    'MENTIONED'
                )
                AND category = 'SOCIAL'
            )
            OR
            (
                event_type IN (
                    'POST_PUBLISHED',
                    'POST_UPLOAD_FAILED',
                    'USERNAME_CHANGED',
                    'USERNAME_CHANGE_AVAILABLE',
                    'PASSWORD_CHANGED',
                    'PROFILE_UPDATED',
                    'PROFILE_PHOTO_UPDATED',
                    'PROFILE_LOCATION_UPDATED',
                    'EXP_REWARDED'
                )
                AND category = 'SYSTEM'
            )
        ),
    CONSTRAINT user_notifications_payload_object_chk
        CHECK (jsonb_typeof(payload) = 'object'),
    CONSTRAINT user_notifications_actor_category_chk
        CHECK (category <> 'SYSTEM' OR actor_user_id IS NULL)
);

CREATE UNIQUE INDEX user_notifications_recipient_idempotency_uq
    ON public.user_notifications (recipient_user_id, idempotency_key);

CREATE INDEX user_notifications_inbox_idx
    ON public.user_notifications (recipient_user_id, created_at DESC, id DESC);

CREATE INDEX user_notifications_unread_idx
    ON public.user_notifications (recipient_user_id, created_at DESC)
    WHERE read_at IS NULL;

COMMENT ON TABLE public.user_notifications IS
    'Unified persistent in-app Activity notifications. Social and system events share one recipient-owned inbox.';
COMMENT ON COLUMN public.user_notifications.actor_user_id IS
    'Stable account ID for social activity. System notifications have no actor.';
COMMENT ON COLUMN public.user_notifications.idempotency_key IS
    'Stable source-event key scoped to the recipient. Duplicate event delivery is ignored.';
COMMENT ON COLUMN public.user_notifications.fixture_run_id IS
    'Optional development fixture ownership. Deleting the fixture run also removes its generated notifications.';

COMMIT;
