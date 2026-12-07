BEGIN;

DROP INDEX IF EXISTS location_presence_grants_user_location_uidx;

ALTER TABLE location_presence_grants
DROP CONSTRAINT location_presence_grants_state_period_chk;

-- Restore non-null timestamps for compatibility with the previous schema.
-- These reconstructed timestamps are only for rollback compatibility.
UPDATE location_presence_grants
SET
    verified_at = COALESCE(
        verified_at,
        evaluated_at,
        created_at
    ),
    expires_at = COALESCE(
        expires_at,
        COALESCE(
            verified_at,
            evaluated_at,
            created_at
        ) + INTERVAL '1 second'
    );

ALTER TABLE location_presence_grants
ALTER COLUMN verified_at
SET NOT NULL,
ALTER COLUMN expires_at
SET NOT NULL;

ALTER TABLE location_presence_grants
ADD CONSTRAINT location_presence_grants_period_chk CHECK (expires_at > verified_at);

ALTER TABLE location_presence_grants
DROP COLUMN observed_at,
DROP COLUMN evaluated_at;

COMMIT;