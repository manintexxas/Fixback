DROP INDEX IF EXISTS public.refresh_sessions_active_expiry_idx;

ALTER TABLE public.refresh_sessions
    DROP CONSTRAINT IF EXISTS refresh_sessions_revocation_reason_chk;

ALTER TABLE public.refresh_sessions
    ADD CONSTRAINT refresh_sessions_revocation_reason_chk
    CHECK (
        revocation_reason IS NULL
        OR revocation_reason IN (
            'ROTATED',
            'LOGOUT',
            'LOGOUT_ALL',
            'REUSE_DETECTED',
            'ACCOUNT_INACTIVE',
            'SECURITY'
        )
    );

ALTER TABLE public.refresh_sessions
    DROP COLUMN IF EXISTS expires_at;
