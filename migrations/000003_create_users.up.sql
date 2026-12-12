-- Active: 1796614802250@@127.0.0.1@5432@fixback_app
CREATE TABLE users (
    id UUID PRIMARY KEY,
    username TEXT NOT NULL,
    password_hash TEXT NOT NULL,
    status VARCHAR(20) NOT NULL DEFAULT 'ACTIVE',
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    deleted_at TIMESTAMPTZ NULL,

    CONSTRAINT users_username_not_empty_chk
        CHECK (username <> ''),
    CONSTRAINT users_password_hash_not_empty_chk
        CHECK (password_hash <> ''),
    CONSTRAINT users_status_chk
        CHECK (status IN ('ACTIVE', 'SUSPENDED', 'DISABLED'))
);

-- Username uniqueness is case-insensitive for ASCII characters.
-- The original username value is retained for display.
-- Soft-deleted accounts do not reserve their former username.
-- Character allow/deny rules belong to the application's Normalize library.
CREATE UNIQUE INDEX users_username_ci_active_uq
    ON users ((LOWER(username COLLATE "C")))
    WHERE deleted_at IS NULL;

COMMENT ON TABLE users IS
    'End-user accounts. This migration is for username/password login only.';

COMMENT ON COLUMN users.username IS
    'Original username casing is preserved. Application Normalize library owns username character policy.';

COMMENT ON COLUMN users.deleted_at IS
    'Soft-delete marker. A username may be reused after this value is set.';

COMMENT ON INDEX users_username_ci_active_uq IS
    'Case-insensitive uniqueness for non-deleted usernames; uses C collation for predictable ASCII folding.';
