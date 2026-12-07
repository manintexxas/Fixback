-- Active: 1796614802250@@127.0.0.1@5432@fixback_app
-- FIXBACK Location Domain V1
-- PostgreSQL 18+ with PostGIS installed on the database server.
-- Apply this migration to the FIXBACK application database.

BEGIN;

CREATE EXTENSION IF NOT EXISTS postgis;

-- -----------------------------------------------------------------------------
-- Organizations
-- Organization hierarchy is independent from the physical location hierarchy.
-- A parent organization may have zero or many child organizations.
-- -----------------------------------------------------------------------------

CREATE TABLE organizations (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    parent_organization_id UUID NULL,
    name TEXT NOT NULL,
    organization_type TEXT NOT NULL,
    status TEXT NOT NULL DEFAULT 'ACTIVE',
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT organizations_parent_fk
        FOREIGN KEY (parent_organization_id)
        REFERENCES organizations (id)
        ON UPDATE RESTRICT
        ON DELETE RESTRICT,
    CONSTRAINT organizations_not_own_parent_chk
        CHECK (parent_organization_id IS NULL OR parent_organization_id <> id),
    CONSTRAINT organizations_name_not_empty_chk
        CHECK (BTRIM(name) <> ''),
    CONSTRAINT organizations_type_not_empty_chk
        CHECK (BTRIM(organization_type) <> ''),
    CONSTRAINT organizations_status_chk
        CHECK (status IN ('ACTIVE', 'INACTIVE', 'SUSPENDED'))
);

CREATE INDEX organizations_parent_idx
    ON organizations (parent_organization_id);

CREATE UNIQUE INDEX organizations_root_name_uidx
    ON organizations (LOWER(name))
    WHERE parent_organization_id IS NULL;

CREATE UNIQUE INDEX organizations_child_name_uidx
    ON organizations (parent_organization_id, LOWER(name))
    WHERE parent_organization_id IS NOT NULL;

COMMENT ON TABLE organizations IS
    'Organization hierarchy. This hierarchy is independent from locations.';

-- One organization may receive FIXBACK access independently from its existence
-- in the organization registry or its participation at a physical location.
CREATE TABLE organization_access_grants (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    organization_id UUID NOT NULL,
    granted_by_organization_id UUID NULL,
    status TEXT NOT NULL DEFAULT 'PENDING',
    granted_at TIMESTAMPTZ NULL,
    expires_at TIMESTAMPTZ NULL,
    revoked_at TIMESTAMPTZ NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT organization_access_grants_org_fk
        FOREIGN KEY (organization_id)
        REFERENCES organizations (id)
        ON UPDATE RESTRICT
        ON DELETE RESTRICT,
    CONSTRAINT organization_access_grants_granted_by_fk
        FOREIGN KEY (granted_by_organization_id)
        REFERENCES organizations (id)
        ON UPDATE RESTRICT
        ON DELETE RESTRICT,
    CONSTRAINT organization_access_grants_not_self_granted_chk
        CHECK (
            granted_by_organization_id IS NULL
            OR granted_by_organization_id <> organization_id
        ),
    CONSTRAINT organization_access_grants_status_chk
        CHECK (status IN ('PENDING', 'ACTIVE', 'SUSPENDED', 'REVOKED')),
    CONSTRAINT organization_access_grants_expiry_chk
        CHECK (expires_at IS NULL OR granted_at IS NULL OR expires_at > granted_at),
    CONSTRAINT organization_access_grants_revoked_at_chk
        CHECK (status <> 'REVOKED' OR revoked_at IS NOT NULL)
);

CREATE UNIQUE INDEX organization_access_grants_current_uidx
    ON organization_access_grants (organization_id)
    WHERE status IN ('PENDING', 'ACTIVE', 'SUSPENDED');

CREATE INDEX organization_access_grants_granted_by_idx
    ON organization_access_grants (granted_by_organization_id)
    WHERE granted_by_organization_id IS NOT NULL;

-- Memberships connect users to organizations.
-- user_id intentionally has no FK in this migration because the Identity/users
-- schema has not been created yet in this repository. Add that FK in the
-- Identity migration once the canonical users table and key are established.
CREATE TABLE organization_memberships (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    organization_id UUID NOT NULL,
    user_id UUID NOT NULL,
    role_code TEXT NOT NULL,
    status TEXT NOT NULL DEFAULT 'INVITED',
    invited_by_user_id UUID NULL,
    joined_at TIMESTAMPTZ NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT organization_memberships_org_fk
        FOREIGN KEY (organization_id)
        REFERENCES organizations (id)
        ON UPDATE RESTRICT
        ON DELETE RESTRICT,
    CONSTRAINT organization_memberships_role_not_empty_chk
        CHECK (BTRIM(role_code) <> ''),
    CONSTRAINT organization_memberships_status_chk
        CHECK (status IN ('INVITED', 'ACTIVE', 'SUSPENDED', 'REVOKED')),
    CONSTRAINT organization_memberships_joined_at_chk
        CHECK (status <> 'ACTIVE' OR joined_at IS NOT NULL),
    CONSTRAINT organization_memberships_org_user_uq
        UNIQUE (organization_id, user_id)
);

CREATE INDEX organization_memberships_user_idx
    ON organization_memberships (user_id);

CREATE INDEX organization_memberships_org_status_idx
    ON organization_memberships (organization_id, status);

COMMENT ON COLUMN organization_memberships.user_id IS
    'References the canonical Identity user ID. FK is deferred until the Identity schema migration exists.';

-- -----------------------------------------------------------------------------
-- Physical locations
-- Hierarchy is independent from organizations and their parent-child tree.
-- -----------------------------------------------------------------------------

CREATE TABLE locations (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    parent_location_id UUID NULL,
    location_type TEXT NOT NULL,
    name TEXT NOT NULL,
    code TEXT NULL,
    status TEXT NOT NULL DEFAULT 'ACTIVE',
    address_text TEXT NULL,
    center_geog GEOGRAPHY(POINT, 4326) NULL,
    boundary_geom GEOMETRY(MULTIPOLYGON, 4326) NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT locations_parent_fk
        FOREIGN KEY (parent_location_id)
        REFERENCES locations (id)
        ON UPDATE RESTRICT
        ON DELETE RESTRICT,
    CONSTRAINT locations_not_own_parent_chk
        CHECK (parent_location_id IS NULL OR parent_location_id <> id),
    CONSTRAINT locations_type_chk
        CHECK (location_type IN ('SITE', 'BUILDING', 'FLOOR', 'ZONE', 'UNIT', 'ACCESS_AREA')),
    CONSTRAINT locations_name_not_empty_chk
        CHECK (BTRIM(name) <> ''),
    CONSTRAINT locations_code_not_empty_chk
        CHECK (code IS NULL OR BTRIM(code) <> ''),
    CONSTRAINT locations_status_chk
        CHECK (status IN ('ACTIVE', 'INACTIVE', 'ARCHIVED')),
    CONSTRAINT locations_boundary_valid_chk
        CHECK (boundary_geom IS NULL OR ST_IsValid(boundary_geom))
);

CREATE INDEX locations_parent_idx
    ON locations (parent_location_id);

CREATE INDEX locations_type_status_idx
    ON locations (location_type, status);

CREATE UNIQUE INDEX locations_root_code_uidx
    ON locations (LOWER(code))
    WHERE parent_location_id IS NULL AND code IS NOT NULL;

CREATE UNIQUE INDEX locations_child_code_uidx
    ON locations (parent_location_id, LOWER(code))
    WHERE parent_location_id IS NOT NULL AND code IS NOT NULL;

CREATE INDEX locations_center_geog_gix
    ON locations USING GIST (center_geog)
    WHERE center_geog IS NOT NULL;

CREATE INDEX locations_boundary_geom_gix
    ON locations USING GIST (boundary_geom)
    WHERE boundary_geom IS NOT NULL;

COMMENT ON TABLE locations IS
    'Physical location hierarchy. Parent-child locations do not imply organizational ownership or FIXBACK participation.';

-- -----------------------------------------------------------------------------
-- Integration and participation
-- One current integration per building; historical terminated integrations remain.
-- A physical location can have at most one current participating organization.
-- -----------------------------------------------------------------------------

CREATE TABLE location_integrations (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    building_location_id UUID NOT NULL,
    organization_id UUID NOT NULL,
    status TEXT NOT NULL DEFAULT 'PENDING',
    activated_at TIMESTAMPTZ NULL,
    terminated_at TIMESTAMPTZ NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT location_integrations_building_fk
        FOREIGN KEY (building_location_id)
        REFERENCES locations (id)
        ON UPDATE RESTRICT
        ON DELETE RESTRICT,
    CONSTRAINT location_integrations_org_fk
        FOREIGN KEY (organization_id)
        REFERENCES organizations (id)
        ON UPDATE RESTRICT
        ON DELETE RESTRICT,
    CONSTRAINT location_integrations_status_chk
        CHECK (status IN ('PENDING', 'ACTIVE', 'SUSPENDED', 'TERMINATED')),
    CONSTRAINT location_integrations_terminated_at_chk
        CHECK (status <> 'TERMINATED' OR terminated_at IS NOT NULL)
);

CREATE UNIQUE INDEX location_integrations_current_building_uidx
    ON location_integrations (building_location_id)
    WHERE status IN ('PENDING', 'ACTIVE', 'SUSPENDED');

CREATE INDEX location_integrations_org_idx
    ON location_integrations (organization_id);

CREATE TABLE location_participations (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    integration_id UUID NOT NULL,
    location_id UUID NOT NULL,
    organization_id UUID NOT NULL,
    status TEXT NOT NULL DEFAULT 'REQUESTED',
    decided_at TIMESTAMPTZ NULL,
    starts_at TIMESTAMPTZ NULL,
    ends_at TIMESTAMPTZ NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT location_participations_integration_fk
        FOREIGN KEY (integration_id)
        REFERENCES location_integrations (id)
        ON UPDATE RESTRICT
        ON DELETE RESTRICT,
    CONSTRAINT location_participations_location_fk
        FOREIGN KEY (location_id)
        REFERENCES locations (id)
        ON UPDATE RESTRICT
        ON DELETE RESTRICT,
    CONSTRAINT location_participations_org_fk
        FOREIGN KEY (organization_id)
        REFERENCES organizations (id)
        ON UPDATE RESTRICT
        ON DELETE RESTRICT,
    CONSTRAINT location_participations_status_chk
        CHECK (status IN ('REQUESTED', 'ACTIVE', 'DECLINED', 'SUSPENDED', 'ENDED')),
    CONSTRAINT location_participations_period_chk
        CHECK (ends_at IS NULL OR starts_at IS NULL OR ends_at > starts_at),
    CONSTRAINT location_participations_org_per_integration_location_uq
        UNIQUE (integration_id, location_id, organization_id)
);

-- Requested/active/suspended participation reserves the location for one
-- responsible organization. DECLINED and ENDED rows remain as history.
CREATE UNIQUE INDEX location_participations_current_location_uidx
    ON location_participations (location_id)
    WHERE status IN ('REQUESTED', 'ACTIVE', 'SUSPENDED');

CREATE INDEX location_participations_org_status_idx
    ON location_participations (organization_id, status);

CREATE INDEX location_participations_integration_idx
    ON location_participations (integration_id, location_id);

-- -----------------------------------------------------------------------------
-- Organization membership scoped to physical locations
-- -----------------------------------------------------------------------------

CREATE TABLE location_assignments (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    organization_membership_id UUID NOT NULL,
    location_id UUID NOT NULL,
    role_code TEXT NOT NULL,
    scope_mode TEXT NOT NULL DEFAULT 'SELF_ONLY',
    status TEXT NOT NULL DEFAULT 'ACTIVE',
    assigned_by_membership_id UUID NULL,
    starts_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    ends_at TIMESTAMPTZ NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT location_assignments_membership_fk
        FOREIGN KEY (organization_membership_id)
        REFERENCES organization_memberships (id)
        ON UPDATE RESTRICT
        ON DELETE RESTRICT,
    CONSTRAINT location_assignments_location_fk
        FOREIGN KEY (location_id)
        REFERENCES locations (id)
        ON UPDATE RESTRICT
        ON DELETE RESTRICT,
    CONSTRAINT location_assignments_assigned_by_fk
        FOREIGN KEY (assigned_by_membership_id)
        REFERENCES organization_memberships (id)
        ON UPDATE RESTRICT
        ON DELETE RESTRICT,
    CONSTRAINT location_assignments_role_not_empty_chk
        CHECK (BTRIM(role_code) <> ''),
    CONSTRAINT location_assignments_scope_chk
        CHECK (scope_mode IN ('SELF_ONLY', 'SELF_AND_DESCENDANTS')),
    CONSTRAINT location_assignments_status_chk
        CHECK (status IN ('ACTIVE', 'REVOKED', 'EXPIRED')),
    CONSTRAINT location_assignments_period_chk
        CHECK (ends_at IS NULL OR ends_at > starts_at)
);

CREATE UNIQUE INDEX location_assignments_current_membership_location_uidx
    ON location_assignments (organization_membership_id, location_id)
    WHERE status = 'ACTIVE';

CREATE INDEX location_assignments_location_status_idx
    ON location_assignments (location_id, status);

-- -----------------------------------------------------------------------------
-- Physical access points and revocable codes (e.g. QR codes)
-- -----------------------------------------------------------------------------

CREATE TABLE location_access_points (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    location_id UUID NOT NULL,
    name TEXT NOT NULL,
    access_type TEXT NOT NULL,
    status TEXT NOT NULL DEFAULT 'ACTIVE',
    point_geog GEOGRAPHY(POINT, 4326) NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT location_access_points_location_fk
        FOREIGN KEY (location_id)
        REFERENCES locations (id)
        ON UPDATE RESTRICT
        ON DELETE RESTRICT,
    CONSTRAINT location_access_points_name_not_empty_chk
        CHECK (BTRIM(name) <> ''),
    CONSTRAINT location_access_points_type_not_empty_chk
        CHECK (BTRIM(access_type) <> ''),
    CONSTRAINT location_access_points_status_chk
        CHECK (status IN ('ACTIVE', 'INACTIVE'))
);

CREATE INDEX location_access_points_location_status_idx
    ON location_access_points (location_id, status);

CREATE INDEX location_access_points_point_geog_gix
    ON location_access_points USING GIST (point_geog)
    WHERE point_geog IS NOT NULL;

CREATE TABLE location_codes (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    access_point_id UUID NOT NULL,
    token_hash BYTEA NOT NULL,
    status TEXT NOT NULL DEFAULT 'ACTIVE',
    expires_at TIMESTAMPTZ NULL,
    revoked_at TIMESTAMPTZ NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT location_codes_access_point_fk
        FOREIGN KEY (access_point_id)
        REFERENCES location_access_points (id)
        ON UPDATE RESTRICT
        ON DELETE RESTRICT,
    CONSTRAINT location_codes_token_hash_length_chk
        CHECK (OCTET_LENGTH(token_hash) = 32),
    CONSTRAINT location_codes_status_chk
        CHECK (status IN ('ACTIVE', 'REVOKED')),
    CONSTRAINT location_codes_revoked_at_chk
        CHECK (status <> 'REVOKED' OR revoked_at IS NOT NULL)
);

CREATE UNIQUE INDEX location_codes_token_hash_uidx
    ON location_codes (token_hash);

CREATE INDEX location_codes_access_point_status_idx
    ON location_codes (access_point_id, status);

-- -----------------------------------------------------------------------------
-- Geofences
-- Circle and polygon representations are mutually exclusive per row.
-- Multiple fences per location/purpose are allowed.
-- -----------------------------------------------------------------------------

CREATE TABLE location_geofences (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    location_id UUID NOT NULL,
    name TEXT NOT NULL,
    geofence_type TEXT NOT NULL,
    purpose TEXT NOT NULL,
    center_geog GEOGRAPHY(POINT, 4326) NULL,
    radius_m DOUBLE PRECISION NULL,
    boundary_geom GEOMETRY(MULTIPOLYGON, 4326) NULL,
    status TEXT NOT NULL DEFAULT 'ACTIVE',
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT location_geofences_location_fk
        FOREIGN KEY (location_id)
        REFERENCES locations (id)
        ON UPDATE RESTRICT
        ON DELETE RESTRICT,
    CONSTRAINT location_geofences_name_not_empty_chk
        CHECK (BTRIM(name) <> ''),
    CONSTRAINT location_geofences_type_chk
        CHECK (geofence_type IN ('CIRCLE', 'POLYGON')),
    CONSTRAINT location_geofences_purpose_chk
        CHECK (purpose IN ('PRESENCE', 'DISCOVERY', 'NOTIFICATION')),
    CONSTRAINT location_geofences_status_chk
        CHECK (status IN ('ACTIVE', 'INACTIVE')),
    CONSTRAINT location_geofences_shape_chk
        CHECK (
            (
                geofence_type = 'CIRCLE'
                AND center_geog IS NOT NULL
                AND radius_m IS NOT NULL
                AND radius_m > 0
                AND boundary_geom IS NULL
            )
            OR
            (
                geofence_type = 'POLYGON'
                AND center_geog IS NULL
                AND radius_m IS NULL
                AND boundary_geom IS NOT NULL
            )
        ),
    CONSTRAINT location_geofences_boundary_valid_chk
        CHECK (boundary_geom IS NULL OR ST_IsValid(boundary_geom))
);

CREATE INDEX location_geofences_location_purpose_status_idx
    ON location_geofences (location_id, purpose, status);

CREATE INDEX location_geofences_center_geog_gix
    ON location_geofences USING GIST (center_geog)
    WHERE center_geog IS NOT NULL;

CREATE INDEX location_geofences_boundary_geom_gix
    ON location_geofences USING GIST (boundary_geom)
    WHERE boundary_geom IS NOT NULL;

-- -----------------------------------------------------------------------------
-- Short-lived server-side presence decisions.
-- Raw coordinates are intentionally not persisted in this table.
-- user_id FK is deferred until the Identity/users schema exists.
-- -----------------------------------------------------------------------------

CREATE TABLE location_presence_grants (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id UUID NOT NULL,
    location_id UUID NOT NULL,
    status TEXT NOT NULL,
    verified_at TIMESTAMPTZ NOT NULL,
    expires_at TIMESTAMPTZ NOT NULL,
    accuracy_bucket_m NUMERIC(8, 2) NULL,
    policy_version TEXT NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT location_presence_grants_location_fk
        FOREIGN KEY (location_id)
        REFERENCES locations (id)
        ON UPDATE RESTRICT
        ON DELETE RESTRICT,
    CONSTRAINT location_presence_grants_status_chk
        CHECK (status IN ('IN_RANGE', 'OUT_OF_RANGE', 'UNVERIFIED')),
    CONSTRAINT location_presence_grants_period_chk
        CHECK (expires_at > verified_at),
    CONSTRAINT location_presence_grants_accuracy_chk
        CHECK (accuracy_bucket_m IS NULL OR accuracy_bucket_m >= 0),
    CONSTRAINT location_presence_grants_policy_not_empty_chk
        CHECK (BTRIM(policy_version) <> '')
);

CREATE INDEX location_presence_grants_user_location_expiry_idx
    ON location_presence_grants (user_id, location_id, expires_at DESC);

CREATE INDEX location_presence_grants_expiry_idx
    ON location_presence_grants (expires_at);

COMMENT ON COLUMN location_presence_grants.user_id IS
    'References the canonical Identity user ID. FK is deferred until the Identity schema migration exists.';

COMMIT;
