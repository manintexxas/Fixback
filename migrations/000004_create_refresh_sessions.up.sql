-- Active: 1796614802250@@127.0.0.1@5432@fixback_app
CREATE TABLE refresh_sessions (
    id UUID PRIMARY KEY,
    user_id UUID NOT NULL,
    family_id UUID NOT NULL,
    generation INTEGER NOT NULL,
    token_hash BYTEA NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    last_used_at TIMESTAMPTZ NULL,
    revoked_at TIMESTAMPTZ NULL,
    revocation_reason VARCHAR(30) NULL,
    replaced_by_id UUID NULL,

    CONSTRAINT refresh_sessions_user_fk
        FOREIGN KEY (user_id)
        REFERENCES users (id)
        ON DELETE RESTRICT,

    CONSTRAINT refresh_sessions_replaced_by_fk
        FOREIGN KEY (replaced_by_id)
        REFERENCES refresh_sessions (id)
        ON DELETE RESTRICT,

    CONSTRAINT refresh_sessions_generation_nonnegative_chk
        CHECK (generation >= 0),

    CONSTRAINT refresh_sessions_token_hash_length_chk
        CHECK (OCTET_LENGTH(token_hash) = 32),

    CONSTRAINT refresh_sessions_revocation_reason_chk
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
        ),

    CONSTRAINT refresh_sessions_revocation_state_chk
        CHECK (
            (revoked_at IS NULL AND revocation_reason IS NULL)
            OR
            (revoked_at IS NOT NULL AND revocation_reason IS NOT NULL)
        ),

    CONSTRAINT refresh_sessions_replacement_state_chk
        CHECK (
            replaced_by_id IS NULL
            OR (revoked_at IS NOT NULL AND revocation_reason = 'ROTATED')
        ),

    CONSTRAINT refresh_sessions_family_generation_uq
        UNIQUE (family_id, generation)
);

-- Exactly one current, non-revoked refresh token is allowed per session family.
CREATE UNIQUE INDEX refresh_sessions_one_active_token_per_family_uq
    ON refresh_sessions (family_id)
    WHERE revoked_at IS NULL;

-- Used by logout-all and account-level session revocation.
CREATE INDEX refresh_sessions_active_by_user_idx
    ON refresh_sessions (user_id, created_at DESC)
    WHERE revoked_at IS NULL;

-- Used to inspect/revoke a complete session family and detect token reuse.
CREATE INDEX refresh_sessions_family_generation_idx
    ON refresh_sessions (family_id, generation DESC);

COMMENT ON TABLE refresh_sessions IS
    'One row per refresh-token generation. Raw refresh tokens must never be stored.';

COMMENT ON COLUMN refresh_sessions.family_id IS
    'Groups all rotated refresh tokens belonging to one login session/device.';

COMMENT ON COLUMN refresh_sessions.token_hash IS
    '32-byte keyed HMAC-SHA-256 digest of the opaque refresh token.';

