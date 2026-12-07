BEGIN;

-- The table represents one current decision per principal and location.
-- Refuse to discard existing records if duplicates are present.
DO $$
BEGIN
    IF EXISTS (
        SELECT 1
        FROM location_presence_grants
        GROUP BY user_id, location_id
        HAVING COUNT(*) > 1
    ) THEN
        RAISE EXCEPTION
            'Cannot create current presence grants: duplicate user_id/location_id records exist';
    END IF;
END;
$$;

-- An inactive decision does not represent a live presence grant.
ALTER TABLE location_presence_grants
ALTER COLUMN verified_at
DROP NOT NULL,
ALTER COLUMN expires_at
DROP NOT NULL;

ALTER TABLE location_presence_grants
DROP CONSTRAINT location_presence_grants_period_chk;

-- Keep observation time separate from the time the backend evaluated it.
ALTER TABLE location_presence_grants
ADD COLUMN observed_at TIMESTAMPTZ,
ADD COLUMN evaluated_at TIMESTAMPTZ;

-- Backfill existing records before enforcing NOT NULL.
UPDATE location_presence_grants
SET
    observed_at = created_at,
    evaluated_at = created_at,
    verified_at = CASE
        WHEN status = 'IN_RANGE' THEN verified_at
        ELSE NULL
    END,
    expires_at = CASE
        WHEN status = 'IN_RANGE' THEN expires_at
        ELSE NULL
    END;

ALTER TABLE location_presence_grants
ALTER COLUMN observed_at
SET NOT NULL,
ALTER COLUMN evaluated_at
SET NOT NULL;

ALTER TABLE location_presence_grants
ADD CONSTRAINT location_presence_grants_state_period_chk CHECK (
    (
        status = 'IN_RANGE'
        AND verified_at IS NOT NULL
        AND expires_at IS NOT NULL
        AND expires_at > verified_at
    )
    OR (
        status IN ('OUT_OF_RANGE', 'UNVERIFIED')
        AND verified_at IS NULL
        AND expires_at IS NULL
    )
);

-- This table stores the current state, not a sequence of GPS observations.
CREATE UNIQUE INDEX location_presence_grants_user_location_uidx ON location_presence_grants (user_id, location_id);

COMMENT ON COLUMN location_presence_grants.user_id IS 'Backend principal ID. In the current development MVP this is the fixed Mock Identity UUID.';

COMMENT ON COLUMN location_presence_grants.observed_at IS 'Timestamp supplied by the trusted observation pipeline for the location measurement.';

COMMENT ON COLUMN location_presence_grants.evaluated_at IS 'Backend timestamp when the observation was evaluated.';

COMMIT;