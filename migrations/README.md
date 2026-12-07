# FIXBACK Location Domain V1 migration

Files:

- `000001_location_domain.up.sql`: creates the Location Domain V1 schema.
- `000001_location_domain.down.sql`: removes the tables created by the up migration. It deliberately does not drop PostGIS.

## Prerequisites

- Apply to the intended FIXBACK database (`fixback_app` in the current local setup).
- PostGIS server files must be installed for the PostgreSQL 18 installation.
- The database must have PostGIS enabled before spatial tables are created. The up migration includes `CREATE EXTENSION IF NOT EXISTS postgis`; if the application role cannot create the extension, install/enable it once using a PostgreSQL administrator account, then rerun the migration.

Check availability:

```sql
SELECT name, default_version, installed_version
FROM pg_available_extensions
WHERE name = 'postgis';
```

If no row is returned, install the PostGIS bundle matching the installed PostgreSQL major version. If a row is returned with `installed_version` null, the PostGIS files are available but the extension is not enabled in this database.

## Apply

Run `000001_location_domain.up.sql` against `fixback_app` using the VS Code database extension or `psql`.

Example with `psql`:

```cmd
psql -h 127.0.0.1 -p 5432 -U fixback -d fixback_app -v ON_ERROR_STOP=1 -f migrations/000001_location_domain.up.sql
```

## Verify

```sql
SELECT PostGIS_Full_Version();

SELECT table_name
FROM information_schema.tables
WHERE table_schema = 'public'
  AND table_name IN (
    'organizations',
    'organization_access_grants',
    'organization_memberships',
    'locations',
    'location_integrations',
    'location_participations',
    'location_assignments',
    'location_access_points',
    'location_codes',
    'location_geofences',
    'location_presence_grants'
  )
ORDER BY table_name;
```

## Important integration note

The current Go repository migration inventory contains no Identity/users migration. Therefore `organization_memberships.user_id` and `location_presence_grants.user_id` are UUID references without foreign keys for now. Add foreign keys in a later migration after the canonical users table and ID convention are established. Do not silently point these fields at a newly invented users table.

Some cross-row business rules are application responsibilities in V1:

- validating that `location_integrations.building_location_id` references a `BUILDING` location;
- validating that a participated location is inside the integration building's subtree;
- validating that the participating organization is eligible under the integration's organization hierarchy;
- preventing cycles in organization and location parent-child trees;
- validating that an assigned membership belongs to the organization participating in the target location.

The database enforces direct foreign keys, state checks, current participation uniqueness, and spatial shape consistency. Add stronger database constraints/triggers only when these rules have been finalized and tested.

## Rollback warning

The down migration drops all Location Domain V1 tables and their data. Use it only for a disposable development database or after a deliberate backup/recovery decision.
