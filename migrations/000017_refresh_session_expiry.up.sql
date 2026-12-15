ALTER TABLE public.refresh_sessions
    ADD COLUMN expires_at TIMESTAMPTZ NOT NULL
    DEFAULT (CURRENT_TIMESTAMP + INTERVAL '24 hours');

ALTER TABLE public.refresh_sessions
    DROP CONSTRAINT refresh_sessions_revocation_reason_chk;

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
            'SECURITY',
            'EXPIRED'
        )
    );

CREATE INDEX refresh_sessions_active_expiry_idx
    ON public.refresh_sessions (expires_at)
    WHERE revoked_at IS NULL;

COMMENT ON COLUMN public.refresh_sessions.expires_at IS
    'Absolute server-enforced expiry for this session family. Refresh rotation preserves this timestamp.';
