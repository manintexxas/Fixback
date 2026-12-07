package postgres

import (
	"context"
	"errors"
	"fmt"
	"time"

	"FB/internal/location/domain"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
	"github.com/jackc/pgx/v5/pgtype"
	"github.com/jackc/pgx/v5/pgxpool"
)

type Store struct {
	pool *pgxpool.Pool
}

func New(pool *pgxpool.Pool) *Store {
	return &Store{pool: pool}
}

func mapError(err error) error {
	if err == nil {
		return nil
	}

	if errors.Is(err, pgx.ErrNoRows) {
		return domain.ErrNotFound
	}

	var pgErr *pgconn.PgError
	if errors.As(err, &pgErr) {
		switch pgErr.Code {
		case "23505":
			return fmt.Errorf("%w: %s", domain.ErrConflict, pgErr.ConstraintName)
		case "23503":
			return fmt.Errorf("%w: referenced record does not exist or is still in use", domain.ErrInvalid)
		case "23514", "22P02":
			return fmt.Errorf("%w: %s", domain.ErrInvalid, pgErr.Message)
		}
	}

	return err
}

func stringPtr(value string) *string {
	if value == "" {
		return nil
	}
	return &value
}

func timePtr(value pgtype.Timestamptz) *time.Time {
	if !value.Valid {
		return nil
	}

	v := value.Time
	return &v
}

func floatPtr(value pgtype.Float8) *float64 {
	if !value.Valid {
		return nil
	}

	v := value.Float64
	return &v
}

// Organizations

const organizationColumns = `
	id::text,
	COALESCE(parent_organization_id::text, ''),
	name,
	organization_type,
	status,
	created_at,
	updated_at`

func scanOrganization(row pgx.Row) (domain.Organization, error) {
	var item domain.Organization
	var parent string

	err := row.Scan(
		&item.ID,
		&parent,
		&item.Name,
		&item.OrganizationType,
		&item.Status,
		&item.CreatedAt,
		&item.UpdatedAt,
	)
	if err != nil {
		return domain.Organization{}, mapError(err)
	}

	item.ParentOrganizationID = stringPtr(parent)
	return item, nil
}

func (s *Store) CreateOrganization(
	ctx context.Context,
	name, organizationType string,
	parentID *string,
) (domain.Organization, error) {
	return scanOrganization(s.pool.QueryRow(ctx, `
		INSERT INTO organizations (
			name,
			organization_type,
			parent_organization_id
		)
		VALUES ($1, $2, $3::uuid)
		RETURNING `+organizationColumns,
		name,
		organizationType,
		parentID,
	))
}

func (s *Store) GetOrganization(ctx context.Context, id string) (domain.Organization, error) {
	return scanOrganization(s.pool.QueryRow(ctx, `
		SELECT `+organizationColumns+`
		FROM organizations
		WHERE id = $1::uuid`,
		id,
	))
}

func (s *Store) IsOrganizationWithinHierarchy(
	ctx context.Context,
	rootID, candidateID string,
) (bool, error) {
	var valid bool

	err := s.pool.QueryRow(ctx, `
		WITH RECURSIVE organization_scope(id) AS (
			SELECT id
			FROM organizations
			WHERE id = $1::uuid

			UNION

			SELECT child.id
			FROM organizations child
			JOIN organization_scope parent
				ON child.parent_organization_id = parent.id
		)
		SELECT EXISTS (
			SELECT 1
			FROM organization_scope
			WHERE id = $2::uuid
		)`,
		rootID,
		candidateID,
	).Scan(&valid)

	return valid, mapError(err)
}

func (s *Store) ListOrganizations(
	ctx context.Context,
	filter domain.OrganizationFilter,
) ([]domain.Organization, error) {
	rows, err := s.pool.Query(ctx, `
		SELECT `+organizationColumns+`
		FROM organizations
		WHERE ($1::boolean = FALSE OR parent_organization_id IS NULL)
		  AND ($2::uuid IS NULL OR parent_organization_id = $2::uuid)
		  AND ($3::text IS NULL OR status = $3)
		ORDER BY name, id`,
		filter.RootOnly,
		filter.ParentID,
		filter.Status,
	)
	if err != nil {
		return nil, mapError(err)
	}
	defer rows.Close()

	items := make([]domain.Organization, 0)

	for rows.Next() {
		item, err := scanOrganization(rows)
		if err != nil {
			return nil, err
		}
		items = append(items, item)
	}

	return items, mapError(rows.Err())
}

func (s *Store) UpdateOrganizationStatus(
	ctx context.Context,
	id string,
	status domain.OrganizationStatus,
) (domain.Organization, error) {
	return scanOrganization(s.pool.QueryRow(ctx, `
		UPDATE organizations
		SET status = $2,
		    updated_at = NOW()
		WHERE id = $1::uuid
		RETURNING `+organizationColumns,
		id,
		status,
	))
}

// Organization access grants

const accessGrantColumns = `
	id::text,
	organization_id::text,
	COALESCE(granted_by_organization_id::text, ''),
	status,
	granted_at,
	expires_at,
	revoked_at,
	created_at,
	updated_at`

func scanAccessGrant(row pgx.Row) (domain.OrganizationAccessGrant, error) {
	var item domain.OrganizationAccessGrant
	var grantedBy string
	var grantedAt, expiresAt, revokedAt pgtype.Timestamptz

	err := row.Scan(
		&item.ID,
		&item.OrganizationID,
		&grantedBy,
		&item.Status,
		&grantedAt,
		&expiresAt,
		&revokedAt,
		&item.CreatedAt,
		&item.UpdatedAt,
	)
	if err != nil {
		return domain.OrganizationAccessGrant{}, mapError(err)
	}

	item.GrantedByOrganizationID = stringPtr(grantedBy)
	item.GrantedAt = timePtr(grantedAt)
	item.ExpiresAt = timePtr(expiresAt)
	item.RevokedAt = timePtr(revokedAt)

	return item, nil
}

func (s *Store) CreateAccessGrant(
	ctx context.Context,
	organizationID string,
	grantedBy *string,
) (domain.OrganizationAccessGrant, error) {
	return scanAccessGrant(s.pool.QueryRow(ctx, `
		INSERT INTO organization_access_grants (
			organization_id,
			granted_by_organization_id
		)
		VALUES ($1::uuid, $2::uuid)
		RETURNING `+accessGrantColumns,
		organizationID,
		grantedBy,
	))
}

func (s *Store) GetAccessGrant(
	ctx context.Context,
	id string,
) (domain.OrganizationAccessGrant, error) {
	return scanAccessGrant(s.pool.QueryRow(ctx, `
		SELECT `+accessGrantColumns+`
		FROM organization_access_grants
		WHERE id = $1::uuid`,
		id,
	))
}

func (s *Store) TransitionAccessGrant(
	ctx context.Context,
	id string,
	from, to domain.AccessGrantStatus,
) (domain.OrganizationAccessGrant, error) {
	return scanAccessGrant(s.pool.QueryRow(ctx, `
		UPDATE organization_access_grants
		SET status = $3,
		    granted_at = CASE
				WHEN $3 = 'ACTIVE' THEN COALESCE(granted_at, NOW())
				ELSE granted_at
			END,
		    revoked_at = CASE
				WHEN $3 = 'REVOKED' THEN NOW()
				ELSE revoked_at
			END,
		    updated_at = NOW()
		WHERE id = $1::uuid
		  AND status = $2
		RETURNING `+accessGrantColumns,
		id,
		from,
		to,
	))
}

// Organization memberships

const membershipColumns = `
	id::text,
	organization_id::text,
	user_id::text,
	role_code,
	status,
	COALESCE(invited_by_user_id::text, ''),
	joined_at,
	created_at,
	updated_at`

func scanMembership(row pgx.Row) (domain.OrganizationMembership, error) {
	var item domain.OrganizationMembership
	var invitedBy string
	var joinedAt pgtype.Timestamptz

	err := row.Scan(
		&item.ID,
		&item.OrganizationID,
		&item.UserID,
		&item.RoleCode,
		&item.Status,
		&invitedBy,
		&joinedAt,
		&item.CreatedAt,
		&item.UpdatedAt,
	)
	if err != nil {
		return domain.OrganizationMembership{}, mapError(err)
	}

	item.InvitedByUserID = stringPtr(invitedBy)
	item.JoinedAt = timePtr(joinedAt)

	return item, nil
}

func (s *Store) CreateMembership(
	ctx context.Context,
	organizationID, userID, roleCode string,
	invitedBy *string,
) (domain.OrganizationMembership, error) {
	return scanMembership(s.pool.QueryRow(ctx, `
		INSERT INTO organization_memberships (
			organization_id,
			user_id,
			role_code,
			invited_by_user_id
		)
		VALUES ($1::uuid, $2::uuid, $3, $4::uuid)
		RETURNING `+membershipColumns,
		organizationID,
		userID,
		roleCode,
		invitedBy,
	))
}

func (s *Store) GetMembership(
	ctx context.Context,
	id string,
) (domain.OrganizationMembership, error) {
	return scanMembership(s.pool.QueryRow(ctx, `
		SELECT `+membershipColumns+`
		FROM organization_memberships
		WHERE id = $1::uuid`,
		id,
	))
}

func (s *Store) ListMemberships(
	ctx context.Context,
	organizationID string,
) ([]domain.OrganizationMembership, error) {
	rows, err := s.pool.Query(ctx, `
		SELECT `+membershipColumns+`
		FROM organization_memberships
		WHERE organization_id = $1::uuid
		ORDER BY created_at DESC, id`,
		organizationID,
	)
	if err != nil {
		return nil, mapError(err)
	}
	defer rows.Close()

	items := make([]domain.OrganizationMembership, 0)

	for rows.Next() {
		item, err := scanMembership(rows)
		if err != nil {
			return nil, err
		}
		items = append(items, item)
	}

	return items, mapError(rows.Err())
}

func (s *Store) TransitionMembership(
	ctx context.Context,
	id string,
	from, to domain.MembershipStatus,
) (domain.OrganizationMembership, error) {
	return scanMembership(s.pool.QueryRow(ctx, `
		UPDATE organization_memberships
		SET status = $3,
		    joined_at = CASE
				WHEN $3 = 'ACTIVE' THEN COALESCE(joined_at, NOW())
				ELSE joined_at
			END,
		    updated_at = NOW()
		WHERE id = $1::uuid
		  AND status = $2
		RETURNING `+membershipColumns,
		id,
		from,
		to,
	))
}

// Physical locations

const locationColumns = `
	id::text,
	COALESCE(parent_location_id::text, ''),
	location_type,
	name,
	COALESCE(code, ''),
	status,
	COALESCE(address_text, ''),
	ST_Y(center_geog::geometry),
	ST_X(center_geog::geometry),
	created_at,
	updated_at`

func scanLocation(row pgx.Row) (domain.Location, error) {
	var item domain.Location
	var parent, code, address string
	var lat, lon pgtype.Float8

	err := row.Scan(
		&item.ID,
		&parent,
		&item.LocationType,
		&item.Name,
		&code,
		&item.Status,
		&address,
		&lat,
		&lon,
		&item.CreatedAt,
		&item.UpdatedAt,
	)
	if err != nil {
		return domain.Location{}, mapError(err)
	}

	item.ParentLocationID = stringPtr(parent)
	item.Code = stringPtr(code)
	item.AddressText = stringPtr(address)

	if latitude, longitude := floatPtr(lat), floatPtr(lon); latitude != nil && longitude != nil {
		item.Center = &domain.Coordinate{
			Latitude:  *latitude,
			Longitude: *longitude,
		}
	}

	return item, nil
}

func (s *Store) CreateLocation(
	ctx context.Context,
	item domain.Location,
) (domain.Location, error) {
	var latitude, longitude *float64

	if item.Center != nil {
		latitude = &item.Center.Latitude
		longitude = &item.Center.Longitude
	}

	return scanLocation(s.pool.QueryRow(ctx, `
		INSERT INTO locations (
			parent_location_id,
			location_type,
			name,
			code,
			address_text,
			center_geog
		)
		VALUES (
			$1::uuid,
			$2,
			$3,
			$4,
			$5,
			CASE
				WHEN $6::double precision IS NULL
				  OR $7::double precision IS NULL
				THEN NULL
				ELSE ST_SetSRID(
					ST_MakePoint($7, $6),
					4326
				)::geography
			END
		)
		RETURNING `+locationColumns,
		item.ParentLocationID,
		item.LocationType,
		item.Name,
		item.Code,
		item.AddressText,
		latitude,
		longitude,
	))
}

func (s *Store) GetLocation(
	ctx context.Context,
	id string,
) (domain.Location, error) {
	return scanLocation(s.pool.QueryRow(ctx, `
		SELECT `+locationColumns+`
		FROM locations
		WHERE id = $1::uuid`,
		id,
	))
}

func (s *Store) ListLocations(
	ctx context.Context,
	filter domain.LocationFilter,
) ([]domain.Location, error) {
	rows, err := s.pool.Query(ctx, `
		SELECT `+locationColumns+`
		FROM locations
		WHERE ($1::boolean = FALSE OR parent_location_id IS NULL)
		  AND ($2::uuid IS NULL OR parent_location_id = $2::uuid)
		  AND ($3::text IS NULL OR location_type = $3)
		  AND ($4::text IS NULL OR status = $4)
		ORDER BY name, id`,
		filter.RootOnly,
		filter.ParentID,
		filter.Type,
		filter.Status,
	)
	if err != nil {
		return nil, mapError(err)
	}
	defer rows.Close()

	items := make([]domain.Location, 0)

	for rows.Next() {
		item, err := scanLocation(rows)
		if err != nil {
			return nil, err
		}
		items = append(items, item)
	}

	return items, mapError(rows.Err())
}

func (s *Store) UpdateLocationStatus(
	ctx context.Context,
	id string,
	status domain.LocationStatus,
) (domain.Location, error) {
	return scanLocation(s.pool.QueryRow(ctx, `
		UPDATE locations
		SET status = $2,
		    updated_at = NOW()
		WHERE id = $1::uuid
		RETURNING `+locationColumns,
		id,
		status,
	))
}

// Building integrations

const integrationColumns = `
	id::text,
	building_location_id::text,
	organization_id::text,
	status,
	activated_at,
	terminated_at,
	created_at,
	updated_at`

func scanIntegration(row pgx.Row) (domain.Integration, error) {
	var item domain.Integration
	var activatedAt, terminatedAt pgtype.Timestamptz

	err := row.Scan(
		&item.ID,
		&item.BuildingLocationID,
		&item.OrganizationID,
		&item.Status,
		&activatedAt,
		&terminatedAt,
		&item.CreatedAt,
		&item.UpdatedAt,
	)
	if err != nil {
		return domain.Integration{}, mapError(err)
	}

	item.ActivatedAt = timePtr(activatedAt)
	item.TerminatedAt = timePtr(terminatedAt)

	return item, nil
}

func (s *Store) CreateIntegration(
	ctx context.Context,
	buildingLocationID, organizationID string,
) (domain.Integration, error) {
	return scanIntegration(s.pool.QueryRow(ctx, `
		INSERT INTO location_integrations (
			building_location_id,
			organization_id
		)
		VALUES ($1::uuid, $2::uuid)
		RETURNING `+integrationColumns,
		buildingLocationID,
		organizationID,
	))
}

func (s *Store) GetIntegration(
	ctx context.Context,
	id string,
) (domain.Integration, error) {
	return scanIntegration(s.pool.QueryRow(ctx, `
		SELECT `+integrationColumns+`
		FROM location_integrations
		WHERE id = $1::uuid`,
		id,
	))
}

func (s *Store) GetCurrentIntegrationByBuilding(
	ctx context.Context,
	buildingLocationID string,
) (domain.Integration, error) {
	return scanIntegration(s.pool.QueryRow(ctx, `
		SELECT `+integrationColumns+`
		FROM location_integrations
		WHERE building_location_id = $1::uuid
		  AND status IN ('PENDING', 'ACTIVE', 'SUSPENDED')`,
		buildingLocationID,
	))
}

func (s *Store) TransitionIntegration(
	ctx context.Context,
	id string,
	from, to domain.IntegrationStatus,
) (domain.Integration, error) {
	return scanIntegration(s.pool.QueryRow(ctx, `
		UPDATE location_integrations
		SET status = $3,
		    activated_at = CASE
				WHEN $3 = 'ACTIVE' THEN COALESCE(activated_at, NOW())
				ELSE activated_at
			END,
		    terminated_at = CASE
				WHEN $3 = 'TERMINATED' THEN NOW()
				ELSE terminated_at
			END,
		    updated_at = NOW()
		WHERE id = $1::uuid
		  AND status = $2
		RETURNING `+integrationColumns,
		id,
		from,
		to,
	))
}

// Location participation

const participationColumns = `
	id::text,
	integration_id::text,
	location_id::text,
	organization_id::text,
	status,
	decided_at,
	starts_at,
	ends_at,
	created_at,
	updated_at`

func scanParticipation(row pgx.Row) (domain.Participation, error) {
	var item domain.Participation
	var decidedAt, startsAt, endsAt pgtype.Timestamptz

	err := row.Scan(
		&item.ID,
		&item.IntegrationID,
		&item.LocationID,
		&item.OrganizationID,
		&item.Status,
		&decidedAt,
		&startsAt,
		&endsAt,
		&item.CreatedAt,
		&item.UpdatedAt,
	)
	if err != nil {
		return domain.Participation{}, mapError(err)
	}

	item.DecidedAt = timePtr(decidedAt)
	item.StartsAt = timePtr(startsAt)
	item.EndsAt = timePtr(endsAt)

	return item, nil
}

func (s *Store) IsParticipationWithinScope(
	ctx context.Context,
	integrationID, locationID, organizationID string,
) (bool, error) {
	var valid bool

	err := s.pool.QueryRow(ctx, `
		WITH RECURSIVE active_integration AS (
			SELECT building_location_id, organization_id
			FROM location_integrations
			WHERE id = $1::uuid
			  AND status = 'ACTIVE'
		),
		location_scope(id) AS (
			SELECT building_location_id
			FROM active_integration

			UNION

			SELECT child.id
			FROM locations child
			JOIN location_scope parent
				ON child.parent_location_id = parent.id
		),
		organization_scope(id) AS (
			SELECT organization_id
			FROM active_integration

			UNION

			SELECT child.id
			FROM organizations child
			JOIN organization_scope parent
				ON child.parent_organization_id = parent.id
		)
		SELECT
			EXISTS (
				SELECT 1
				FROM location_scope
				WHERE id = $2::uuid
			)
			AND EXISTS (
				SELECT 1
				FROM organization_scope
				WHERE id = $3::uuid
			)`,
		integrationID,
		locationID,
		organizationID,
	).Scan(&valid)

	return valid, mapError(err)
}

func (s *Store) CreateParticipation(
	ctx context.Context,
	integrationID, locationID, organizationID string,
) (domain.Participation, error) {
	return scanParticipation(s.pool.QueryRow(ctx, `
		INSERT INTO location_participations (
			integration_id,
			location_id,
			organization_id
		)
		VALUES ($1::uuid, $2::uuid, $3::uuid)
		RETURNING `+participationColumns,
		integrationID,
		locationID,
		organizationID,
	))
}

func (s *Store) GetParticipation(
	ctx context.Context,
	id string,
) (domain.Participation, error) {
	return scanParticipation(s.pool.QueryRow(ctx, `
		SELECT `+participationColumns+`
		FROM location_participations
		WHERE id = $1::uuid`,
		id,
	))
}

func (s *Store) ListParticipations(
	ctx context.Context,
	integrationID string,
) ([]domain.Participation, error) {
	rows, err := s.pool.Query(ctx, `
		SELECT `+participationColumns+`
		FROM location_participations
		WHERE integration_id = $1::uuid
		ORDER BY created_at DESC, id`,
		integrationID,
	)
	if err != nil {
		return nil, mapError(err)
	}
	defer rows.Close()

	items := make([]domain.Participation, 0)

	for rows.Next() {
		item, err := scanParticipation(rows)
		if err != nil {
			return nil, err
		}
		items = append(items, item)
	}

	return items, mapError(rows.Err())
}

func (s *Store) TransitionParticipation(
	ctx context.Context,
	id string,
	from, to domain.ParticipationStatus,
) (domain.Participation, error) {
	return scanParticipation(s.pool.QueryRow(ctx, `
		UPDATE location_participations
		SET status = $3,
		    decided_at = CASE
				WHEN $3 IN ('ACTIVE', 'DECLINED')
				THEN COALESCE(decided_at, NOW())
				ELSE decided_at
			END,
		    starts_at = CASE
				WHEN $3 = 'ACTIVE' THEN COALESCE(starts_at, NOW())
				ELSE starts_at
			END,
		    ends_at = CASE
				WHEN $3 = 'ENDED' THEN COALESCE(ends_at, NOW())
				ELSE ends_at
			END,
		    updated_at = NOW()
		WHERE id = $1::uuid
		  AND status = $2
		RETURNING `+participationColumns,
		id,
		from,
		to,
	))
}

// Location assignments

const assignmentColumns = `
	id::text,
	organization_membership_id::text,
	location_id::text,
	role_code,
	scope_mode,
	status,
	COALESCE(assigned_by_membership_id::text, ''),
	starts_at,
	ends_at,
	created_at,
	updated_at`

func scanAssignment(row pgx.Row) (domain.LocationAssignment, error) {
	var item domain.LocationAssignment
	var assignedBy string
	var endsAt pgtype.Timestamptz

	err := row.Scan(
		&item.ID,
		&item.OrganizationMembershipID,
		&item.LocationID,
		&item.RoleCode,
		&item.ScopeMode,
		&item.Status,
		&assignedBy,
		&item.StartsAt,
		&endsAt,
		&item.CreatedAt,
		&item.UpdatedAt,
	)
	if err != nil {
		return domain.LocationAssignment{}, mapError(err)
	}

	item.AssignedByMembershipID = stringPtr(assignedBy)
	item.EndsAt = timePtr(endsAt)

	return item, nil
}

func (s *Store) CreateAssignment(
	ctx context.Context,
	item domain.LocationAssignment,
) (domain.LocationAssignment, error) {
	return scanAssignment(s.pool.QueryRow(ctx, `
		INSERT INTO location_assignments (
			organization_membership_id,
			location_id,
			role_code,
			scope_mode,
			assigned_by_membership_id,
			starts_at
		)
		VALUES (
			$1::uuid,
			$2::uuid,
			$3,
			$4,
			$5::uuid,
			COALESCE($6::timestamptz, NOW())
		)
		RETURNING `+assignmentColumns,
		item.OrganizationMembershipID,
		item.LocationID,
		item.RoleCode,
		item.ScopeMode,
		item.AssignedByMembershipID,
		item.StartsAt,
	))
}

func (s *Store) ListAssignments(
	ctx context.Context,
	locationID string,
) ([]domain.LocationAssignment, error) {
	rows, err := s.pool.Query(ctx, `
		SELECT `+assignmentColumns+`
		FROM location_assignments
		WHERE location_id = $1::uuid
		ORDER BY created_at DESC, id`,
		locationID,
	)
	if err != nil {
		return nil, mapError(err)
	}
	defer rows.Close()

	items := make([]domain.LocationAssignment, 0)

	for rows.Next() {
		item, err := scanAssignment(rows)
		if err != nil {
			return nil, err
		}
		items = append(items, item)
	}

	return items, mapError(rows.Err())
}

func (s *Store) IsMembershipActive(
	ctx context.Context,
	membershipID string,
) (bool, error) {
	var active bool

	err := s.pool.QueryRow(ctx, `
		SELECT EXISTS (
			SELECT 1
			FROM organization_memberships
			WHERE id = $1::uuid
			  AND status = 'ACTIVE'
		)`,
		membershipID,
	).Scan(&active)

	return active, mapError(err)
}

var _ domain.Repository = (*Store)(nil)
