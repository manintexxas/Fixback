CREATE TABLE auth_events (
    id UUID PRIMARY KEY,
    user_id UUID NULL,
    session_family_id UUID NULL,
    event_type VARCHAR(40) NOT NULL,
    result VARCHAR(20) NOT NULL,
    reason_code VARCHAR(40) NULL,
    occurred_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT auth_events_user_fk
        FOREIGN KEY (user_id)
        REFERENCES users (id)
        ON DELETE SET NULL,

    CONSTRAINT auth_events_result_chk
        CHECK (result IN ('SUCCESS', 'FAILURE'))
);

-- A NULL user_id is valid for failed attempts where the username did not resolve.
CREATE INDEX auth_events_user_occurred_idx
    ON auth_events (user_id, occurred_at DESC)
    WHERE user_id IS NOT NULL;

-- Supports time-bounded operational review and retention cleanup.
CREATE INDEX auth_events_occurred_idx
    ON auth_events (occurred_at DESC);

COMMENT ON TABLE auth_events IS
    'Security-relevant authentication events. Never store passwords or raw tokens here.';

COMMENT ON COLUMN auth_events.session_family_id IS
    'Session family identifier copied for event correlation; intentionally not a foreign key.';
