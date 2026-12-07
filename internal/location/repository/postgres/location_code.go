package postgres

import (
	"context"
	"time"

	"FB/internal/location/domain"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgtype"
)

const locationCodeColumns = `
	id::text,
	access_point_id::text,
	status,
	expires_at,
	revoked_at,
	created_at`

func scanLocationCode(row pgx.Row) (domain.LocationCode, error) {
	var item domain.LocationCode
	var expiresAt, revokedAt pgtype.Timestamptz

	err := row.Scan(
		&item.ID,
		&item.AccessPointID,
		&item.Status,
		&expiresAt,
		&revokedAt,
		&item.CreatedAt,
	)
	if err != nil {
		return domain.LocationCode{}, mapError(err)
	}

	item.ExpiresAt = timePtr(expiresAt)
	item.RevokedAt = timePtr(revokedAt)

	return item, nil
}

func (s *Store) CreateLocationCode(
	ctx context.Context,
	accessPointID string,
	tokenHash [32]byte,
	expiresAt *time.Time,
	at time.Time,
) (domain.LocationCode, error) {
	return scanLocationCode(s.pool.QueryRow(ctx, `
		WITH RECURSIVE location_ancestors(id, parent_location_id) AS (
			SELECT location.id, location.parent_location_id
			FROM location_access_points access_point
			JOIN locations location
				ON location.id = access_point.location_id
			WHERE access_point.id = $1::uuid
			  AND access_point.status = 'ACTIVE'
			  AND location.status = 'ACTIVE'

			UNION

			SELECT parent.id, parent.parent_location_id
			FROM locations parent
			JOIN location_ancestors child
				ON parent.id = child.parent_location_id
		),
		active_integrations AS (
			SELECT
				integration.id,
				integration.organization_id
			FROM location_integrations integration
			JOIN location_ancestors ancestor
				ON ancestor.id = integration.building_location_id
			JOIN locations building
				ON building.id = integration.building_location_id
			JOIN organizations integration_org
				ON integration_org.id = integration.organization_id
			WHERE integration.status = 'ACTIVE'
			  AND integration.activated_at IS NOT NULL
			  AND integration.activated_at <= $4
			  AND building.location_type = 'BUILDING'
			  AND building.status = 'ACTIVE'
			  AND integration_org.status = 'ACTIVE'
		),
		organization_scope(integration_id, organization_id) AS (
			SELECT id, organization_id
			FROM active_integrations

			UNION

			SELECT scope.integration_id, child.id
			FROM organizations child
			JOIN organization_scope scope
				ON child.parent_organization_id = scope.organization_id
		),
		eligible_location AS (
			SELECT DISTINCT participation.location_id
			FROM location_participations participation
			JOIN active_integrations integration
				ON integration.id = participation.integration_id
			JOIN organization_scope scope
				ON scope.integration_id = integration.id
			   AND scope.organization_id = participation.organization_id
			JOIN organizations participating_org
				ON participating_org.id = participation.organization_id
			WHERE participation.status = 'ACTIVE'
			  AND participating_org.status = 'ACTIVE'
			  AND (
				  participation.starts_at IS NULL
				  OR participation.starts_at <= $4
			  )
			  AND (
				  participation.ends_at IS NULL
				  OR participation.ends_at > $4
			  )
		)
		INSERT INTO location_codes (
			access_point_id,
			token_hash,
			expires_at
		)
		SELECT
			access_point.id,
			$2::bytea,
			$3::timestamptz
		FROM location_access_points access_point
		JOIN locations location
			ON location.id = access_point.location_id
		JOIN eligible_location eligible
			ON eligible.location_id = location.id
		WHERE access_point.id = $1::uuid
		  AND access_point.status = 'ACTIVE'
		  AND location.status = 'ACTIVE'
		  AND ($3::timestamptz IS NULL OR $3 > $4)
		RETURNING `+locationCodeColumns,
		accessPointID,
		tokenHash[:],
		expiresAt,
		at,
	))
}

func (s *Store) ResolveLocationCode(
	ctx context.Context,
	tokenHash [32]byte,
	at time.Time,
) (domain.LocationCodeResolution, error) {
	var item domain.LocationCodeResolution

	err := s.pool.QueryRow(ctx, `
		WITH RECURSIVE location_ancestors(id, parent_location_id) AS (
			SELECT location.id, location.parent_location_id
			FROM location_access_points access_point
			JOIN locations location
				ON location.id = access_point.location_id

			UNION

			SELECT parent.id, parent.parent_location_id
			FROM locations parent
			JOIN location_ancestors child
				ON parent.id = child.parent_location_id
		),
		active_integrations AS (
			SELECT
				integration.id,
				integration.organization_id
			FROM location_integrations integration
			JOIN location_ancestors ancestor
				ON ancestor.id = integration.building_location_id
			JOIN locations building
				ON building.id = integration.building_location_id
			JOIN organizations integration_org
				ON integration_org.id = integration.organization_id
			WHERE integration.status = 'ACTIVE'
			  AND integration.activated_at IS NOT NULL
			  AND integration.activated_at <= $2
			  AND building.location_type = 'BUILDING'
			  AND building.status = 'ACTIVE'
			  AND integration_org.status = 'ACTIVE'
		),
		organization_scope(integration_id, organization_id) AS (
			SELECT id, organization_id
			FROM active_integrations

			UNION

			SELECT scope.integration_id, child.id
			FROM organizations child
			JOIN organization_scope scope
				ON child.parent_organization_id = scope.organization_id
		),
		eligible_location AS (
			SELECT DISTINCT participation.location_id
			FROM location_participations participation
			JOIN active_integrations integration
				ON integration.id = participation.integration_id
			JOIN organization_scope scope
				ON scope.integration_id = integration.id
			   AND scope.organization_id = participation.organization_id
			JOIN organizations participating_org
				ON participating_org.id = participation.organization_id
			WHERE participation.status = 'ACTIVE'
			  AND participating_org.status = 'ACTIVE'
			  AND (
				  participation.starts_at IS NULL
				  OR participation.starts_at <= $2
			  )
			  AND (
				  participation.ends_at IS NULL
				  OR participation.ends_at > $2
			  )
		)
		SELECT
			code.id::text,
			access_point.id::text,
			access_point.name,
			access_point.access_type,
			location.id::text,
			location.name,
			location.location_type
		FROM location_codes code
		JOIN location_access_points access_point
			ON access_point.id = code.access_point_id
		JOIN locations location
			ON location.id = access_point.location_id
		JOIN eligible_location eligible
			ON eligible.location_id = location.id
		WHERE code.token_hash = $1::bytea
		  AND code.status = 'ACTIVE'
		  AND code.revoked_at IS NULL
		  AND (
			  code.expires_at IS NULL
			  OR code.expires_at > $2
		  )
		  AND access_point.status = 'ACTIVE'
		  AND location.status = 'ACTIVE'`,
		tokenHash[:],
		at,
	).Scan(
		&item.CodeID,
		&item.AccessPointID,
		&item.AccessPointName,
		&item.AccessType,
		&item.LocationID,
		&item.LocationName,
		&item.LocationType,
	)

	if err != nil {
		return domain.LocationCodeResolution{}, mapError(err)
	}

	return item, nil
}

func (s *Store) RevokeLocationCode(
	ctx context.Context,
	codeID string,
	at time.Time,
) (domain.LocationCode, error) {
	return scanLocationCode(s.pool.QueryRow(ctx, `
		UPDATE location_codes
		SET status = 'REVOKED',
		    revoked_at = $2
		WHERE id = $1::uuid
		  AND status = 'ACTIVE'
		RETURNING `+locationCodeColumns,
		codeID,
		at,
	))
}

var _ domain.LocationCodeRepository = (*Store)(nil)
