BEGIN;

DELETE FROM public.user_notifications
WHERE event_type = 'MESSAGE_RECEIVED';

ALTER TABLE public.user_notifications
    DROP CONSTRAINT user_notifications_event_type_chk;
ALTER TABLE public.user_notifications
    ADD CONSTRAINT user_notifications_event_type_chk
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
    ));

ALTER TABLE public.user_notifications
    DROP CONSTRAINT user_notifications_event_category_chk;
ALTER TABLE public.user_notifications
    ADD CONSTRAINT user_notifications_event_category_chk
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
    );

COMMIT;
