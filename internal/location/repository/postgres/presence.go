package postgres

import (
	"context"
	"errors"
	"fmt"
	"math"
	"strings"
	"time"

	"FB/internal/location/domain"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgtype"
)

const presenceGrantColumns = `
	id::text,
	user_id::text,
	location_id::text,
	status,
	verified_at,
	expires_at,
	COALESCE(accuracy_bucket_m::double precision, 0),
	policy_version,
	observed_at,
	evaluated_at`

func scanPresenceGrant(row pgx.Row) (domain.PresenceGrant, error) {
	var item domain.PresenceGrant
	var verifiedAt, expiresAt pgtype.Timestamptz

	err := row.Scan(
		&item.ID,
		&item.PrincipalID,
		&item.LocationID,
		&item.Status,
		&verifiedAt,
		&expiresAt,
		&item.AccuracyBucketMeters,
		&item.PolicyVersion,
		&item.LastObservationAt,
		&item.LastEvaluatedAt,
	)
	if err != nil {
		return domain.PresenceGrant{}, mapError(err)
	}

	if value := timePtr(verifiedAt); value != nil {
		item.VerifiedAt = *value
	}

	if value := timePtr(expiresAt); value != nil {
		item.ExpiresAt = *value
	}

	return item, nil
}

func (s *Store) GetPresenceGrant(
	ctx context.Context,
	principalID string,
	locationID string,
) (domain.PresenceGrant, error) {
	return scanPresenceGrant(s.pool.QueryRow(ctx, `
		SELECT `+presenceGrantColumns+`
		FROM location_presence_grants
		WHERE user_id = $1::uuid
		  AND location_id = $2::uuid`,
		principalID,
		locationID,
	))
}

func validatePresenceGrant(grant domain.PresenceGrant) error {
	if strings.TrimSpace(grant.PrincipalID) == "" ||
		strings.TrimSpace(grant.LocationID) == "" {
		return fmt.Errorf(
			"%w: principal_id and location_id are required",
			domain.ErrInvalid,
		)
	}

	if strings.TrimSpace(grant.PolicyVersion) == "" {
		return fmt.Errorf(
			"%w: policy_version is required",
			domain.ErrInvalid,
		)
	}

	if grant.LastObservationAt.IsZero() ||
		grant.LastEvaluatedAt.IsZero() {
		return fmt.Errorf(
			"%w: observation and evaluation timestamps are required",
			domain.ErrInvalid,
		)
	}

	if math.IsNaN(grant.AccuracyBucketMeters) ||
		math.IsInf(grant.AccuracyBucketMeters, 0) ||
		grant.AccuracyBucketMeters < 0 {
		return fmt.Errorf(
			"%w: invalid accuracy bucket",
			domain.ErrInvalid,
		)
	}

	switch grant.Status {
	case domain.PresenceInRange:
		if grant.VerifiedAt.IsZero() ||
			grant.ExpiresAt.IsZero() ||
			!grant.ExpiresAt.After(grant.VerifiedAt) {
			return fmt.Errorf(
				"%w: IN_RANGE requires a valid verification period",
				domain.ErrInvalid,
			)
		}

	case domain.PresenceOutOfRange, domain.PresenceUnverified:
		if !grant.VerifiedAt.IsZero() || !grant.ExpiresAt.IsZero() {
			return fmt.Errorf(
				"%w: inactive presence states cannot have an active verification period",
				domain.ErrInvalid,
			)
		}

	default:
		return fmt.Errorf(
			"%w: unknown presence status",
			domain.ErrInvalid,
		)
	}

	return nil
}

// SavePresenceGrant maintains one current record for each principal-location pair.
//
// Older observations cannot overwrite a newer observation. If an older
// observation arrives late, the currently stored grant is returned instead.
func (s *Store) SavePresenceGrant(
	ctx context.Context,
	grant domain.PresenceGrant,
) (domain.PresenceGrant, error) {
	if err := validatePresenceGrant(grant); err != nil {
		return domain.PresenceGrant{}, err
	}

	var verifiedAt, expiresAt any
	if !grant.VerifiedAt.IsZero() {
		verifiedAt = grant.VerifiedAt
	}
	if !grant.ExpiresAt.IsZero() {
		expiresAt = grant.ExpiresAt
	}

	var accuracyBucket any
	if grant.AccuracyBucketMeters > 0 {
		accuracyBucket = grant.AccuracyBucketMeters
	}

	saved, err := scanPresenceGrant(s.pool.QueryRow(ctx, `
		INSERT INTO location_presence_grants (
			user_id,
			location_id,
			status,
			verified_at,
			expires_at,
			accuracy_bucket_m,
			policy_version,
			observed_at,
			evaluated_at
		)
		VALUES (
			$1::uuid,
			$2::uuid,
			$3,
			$4::timestamptz,
			$5::timestamptz,
			$6::numeric,
			$7,
			$8,
			$9
		)
		ON CONFLICT (user_id, location_id)
		DO UPDATE SET
			status = EXCLUDED.status,
			verified_at = EXCLUDED.verified_at,
			expires_at = EXCLUDED.expires_at,
			accuracy_bucket_m = EXCLUDED.accuracy_bucket_m,
			policy_version = EXCLUDED.policy_version,
			observed_at = EXCLUDED.observed_at,
			evaluated_at = EXCLUDED.evaluated_at
		WHERE (
			EXCLUDED.observed_at,
			EXCLUDED.evaluated_at
		) >= (
			location_presence_grants.observed_at,
			location_presence_grants.evaluated_at
		)
		RETURNING `+presenceGrantColumns,
		grant.PrincipalID,
		grant.LocationID,
		grant.Status,
		verifiedAt,
		expiresAt,
		accuracyBucket,
		grant.PolicyVersion,
		grant.LastObservationAt,
		grant.LastEvaluatedAt,
	))

	if errors.Is(err, domain.ErrNotFound) {
		return s.GetPresenceGrant(
			ctx,
			grant.PrincipalID,
			grant.LocationID,
		)
	}

	return saved, err
}

// GetPresenceTargets resolves every active PRESENCE geofence available
// to the requested location through an active building integration.
func (s *Store) GetPresenceTargets(
	ctx context.Context,
	locationID string,
	at time.Time,
) (domain.PresenceTarget, error) {
	if at.IsZero() {
		return domain.PresenceTarget{}, fmt.Errorf(
			"%w: evaluation timestamp is required",
			domain.ErrInvalid,
		)
	}

	rows, err := s.pool.Query(ctx, `
		WITH RECURSIVE location_ancestors(id, parent_location_id) AS (
			SELECT id, parent_location_id
			FROM locations
			WHERE id = $1::uuid

			UNION

			SELECT parent.id, parent.parent_location_id
			FROM locations parent
			JOIN location_ancestors child
				ON parent.id = child.parent_location_id
		),
		active_integrations AS (
			SELECT
				i.id,
				i.building_location_id,
				i.organization_id
			FROM location_integrations i
			JOIN location_ancestors ancestor
				ON ancestor.id = i.building_location_id
			JOIN locations building
				ON building.id = i.building_location_id
			JOIN organizations integration_org
				ON integration_org.id = i.organization_id
			WHERE i.status = 'ACTIVE'
			  AND i.activated_at IS NOT NULL
			  AND i.activated_at <= $2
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
		)
		SELECT DISTINCT g.id::text
		FROM locations location
		JOIN location_participations participation
			ON participation.location_id = location.id
		JOIN active_integrations integration
			ON integration.id = participation.integration_id
		JOIN organization_scope scope
			ON scope.integration_id = integration.id
		   AND scope.organization_id = participation.organization_id
		JOIN organizations participating_org
			ON participating_org.id = participation.organization_id
		JOIN location_geofences g
			ON g.location_id = location.id
		WHERE location.id = $1::uuid
		  AND location.status = 'ACTIVE'
		  AND participation.status = 'ACTIVE'
		  AND participating_org.status = 'ACTIVE'
		  AND (
			participation.starts_at IS NULL
			OR participation.starts_at <= $2
		  )
		  AND (
			participation.ends_at IS NULL
			OR participation.ends_at > $2
		  )
		  AND g.purpose = 'PRESENCE'
		  AND g.status = 'ACTIVE'
		ORDER BY g.id`,
		locationID,
		at,
	)
	if err != nil {
		return domain.PresenceTarget{}, mapError(err)
	}
	defer rows.Close()

	target := domain.PresenceTarget{
		LocationID:  locationID,
		GeofenceIDs: make([]string, 0),
	}

	for rows.Next() {
		var geofenceID string
		if err := rows.Scan(&geofenceID); err != nil {
			return domain.PresenceTarget{}, mapError(err)
		}

		target.GeofenceIDs = append(target.GeofenceIDs, geofenceID)
	}

	if err := rows.Err(); err != nil {
		return domain.PresenceTarget{}, mapError(err)
	}

	if len(target.GeofenceIDs) == 0 {
		return domain.PresenceTarget{}, domain.ErrNotFound
	}

	return target, nil
}

// SignedDistance returns positive meters inside a geofence and negative
// meters outside it. Polygon distance is measured against its boundary,
// not the polygon interior.
func (s *Store) SignedDistance(
	ctx context.Context,
	geofenceID string,
	coordinate domain.Coordinate,
) (float64, error) {
	if math.IsNaN(coordinate.Latitude) ||
		math.IsInf(coordinate.Latitude, 0) ||
		coordinate.Latitude < -90 ||
		coordinate.Latitude > 90 ||
		math.IsNaN(coordinate.Longitude) ||
		math.IsInf(coordinate.Longitude, 0) ||
		coordinate.Longitude < -180 ||
		coordinate.Longitude > 180 {
		return 0, fmt.Errorf(
			"%w: invalid coordinate",
			domain.ErrInvalid,
		)
	}

	var distance float64

	err := s.pool.QueryRow(ctx, `
		WITH sample AS (
			SELECT ST_SetSRID(
				ST_MakePoint($2, $3),
				4326
			) AS geom
		)
		SELECT CASE
			WHEN geofence.geofence_type = 'CIRCLE' THEN
				geofence.radius_m
				- ST_Distance(
					geofence.center_geog,
					sample.geom::geography
				)

			WHEN geofence.geofence_type = 'POLYGON' THEN
				CASE
					WHEN ST_Covers(geofence.boundary_geom, sample.geom) THEN
						ST_Distance(
							ST_Boundary(geofence.boundary_geom)::geography,
							sample.geom::geography
						)
					ELSE
						-ST_Distance(
							ST_Boundary(geofence.boundary_geom)::geography,
							sample.geom::geography
						)
				END
		END
		FROM location_geofences geofence
		CROSS JOIN sample
		WHERE geofence.id = $1::uuid
		  AND geofence.purpose = 'PRESENCE'
		  AND geofence.status = 'ACTIVE'`,
		geofenceID,
		coordinate.Longitude,
		coordinate.Latitude,
	).Scan(&distance)

	if err != nil {
		return 0, mapError(err)
	}

	if math.IsNaN(distance) || math.IsInf(distance, 0) {
		return 0, fmt.Errorf(
			"%w: geofence produced a non-finite distance",
			domain.ErrInvalid,
		)
	}

	return distance, nil
}

var (
	_ domain.PresenceRepository       = (*Store)(nil)
	_ domain.PresenceTargetRepository = (*Store)(nil)
	_ domain.GeofenceEvaluator        = (*Store)(nil)
)
