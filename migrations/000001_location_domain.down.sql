-- FIXBACK Location Domain V1 rollback.
-- PostGIS is intentionally NOT dropped: it may be shared by other schemas/tables.

BEGIN;

DROP TABLE IF EXISTS location_presence_grants;
DROP TABLE IF EXISTS location_geofences;
DROP TABLE IF EXISTS location_codes;
DROP TABLE IF EXISTS location_access_points;
DROP TABLE IF EXISTS location_assignments;
DROP TABLE IF EXISTS location_participations;
DROP TABLE IF EXISTS location_integrations;
DROP TABLE IF EXISTS locations;
DROP TABLE IF EXISTS organization_memberships;
DROP TABLE IF EXISTS organization_access_grants;
DROP TABLE IF EXISTS organizations;

COMMIT;
