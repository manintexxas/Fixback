package postgres

import (
	"context"
	"errors"
	"fmt"
	"time"

	domainprofile "FB/internal/domain/profile"
	"FB/internal/domain/identity"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgtype"
	"github.com/jackc/pgx/v5/pgxpool"
)

// ProfileRepository reads identity and persistent statistics for the
// authenticated account. Password hashes and other authentication secrets
// are never selected by this repository.
type ProfileRepository struct {
	pool *pgxpool.Pool
}

func NewProfileRepository(pool *pgxpool.Pool) *ProfileRepository {
	return &ProfileRepository{pool: pool}
}

func (r *ProfileRepository) FindActiveProfileByID(
	ctx context.Context,
	userID string,
) (domainprofile.CurrentProfile, error) {
	if r == nil || r.pool == nil {
		return domainprofile.CurrentProfile{}, errors.New("profile repository database pool is nil")
	}

	const query = `
SELECT
    u.id::text,
    u.username,
    COALESCE(u.profile_location, ''),
    CURRENT_TIMESTAMP,
    u.profile_photo_changed_at,
    u.profile_photo_changed_at + INTERVAL '336 hours',
    (
        u.profile_photo_changed_at IS NULL
        OR u.profile_photo_changed_at <= CURRENT_TIMESTAMP - INTERVAL '336 hours'
    ),
    EXTRACT(DAY FROM CURRENT_TIMESTAMP AT TIME ZONE 'Asia/Jakarta') >= 8,
    COALESCE(lifetime.posts_count, 0),
    COALESCE(season.posts_actual, 0),
    season.posts_baseline::double precision,
    COALESCE(lifetime.contributions_count, 0),
    COALESCE(season.contributions_actual, 0),
    season.contributions_baseline::double precision,
    COALESCE(lifetime.connections_count, 0),
    COALESCE(season.connections_actual, 0),
    season.connections_baseline::double precision,
    COALESCE(lifetime.impact_count, 0),
    COALESCE(season.impact_actual, 0),
    season.impact_baseline::double precision
FROM public.users AS u
LEFT JOIN public.user_profile_statistics AS lifetime
    ON lifetime.user_id = u.id
LEFT JOIN public.user_profile_season_statistics AS season
    ON season.user_id = u.id
   AND season.season_start =
       DATE_TRUNC('month', CURRENT_TIMESTAMP AT TIME ZONE 'Asia/Jakarta')::date
WHERE u.id = $1::uuid
  AND u.deleted_at IS NULL
  AND u.status = 'ACTIVE'
`

	var (
		account domainprofile.CurrentProfile
		serverNow time.Time
		photoChangedAt, photoNextAvailableAt pgtype.Timestamptz
		photoCanChange bool
		postsBaseline, contributionsBaseline pgtype.Float8
		connectionsBaseline, impactBaseline pgtype.Float8
	)

	err := r.pool.QueryRow(ctx, query, userID).Scan(
		&account.UserID,
		&account.Username,
		&account.LocationLabel,
		&serverNow,
		&photoChangedAt,
		&photoNextAvailableAt,
		&photoCanChange,
		&account.Statistics.SeasonComparisonVisible,
		&account.Statistics.Posts.DisplayCount,
		&account.Statistics.Posts.SeasonActual,
		&postsBaseline,
		&account.Statistics.Contributions.DisplayCount,
		&account.Statistics.Contributions.SeasonActual,
		&contributionsBaseline,
		&account.Statistics.Connections.DisplayCount,
		&account.Statistics.Connections.SeasonActual,
		&connectionsBaseline,
		&account.Statistics.Impact.DisplayCount,
		&account.Statistics.Impact.SeasonActual,
		&impactBaseline,
	)
	if errors.Is(err, pgx.ErrNoRows) {
		return domainprofile.CurrentProfile{}, identity.ErrUserNotFound
	}
	if err != nil {
		return domainprofile.CurrentProfile{}, fmt.Errorf("find active profile by user ID: %w", err)
	}

	account.PhotoCooldown = domainprofile.ProfilePhotoCooldown{
		ServerNow:       serverNow,
		LastChangedAt:   timestamptzValue(photoChangedAt),
		NextAvailableAt: timestamptzValue(photoNextAvailableAt),
		CanChange:       photoCanChange,
	}

	account.Statistics.Posts.SeasonBaseline = float8Value(postsBaseline)
	account.Statistics.Contributions.SeasonBaseline = float8Value(contributionsBaseline)
	account.Statistics.Connections.SeasonBaseline = float8Value(connectionsBaseline)
	account.Statistics.Impact.SeasonBaseline = float8Value(impactBaseline)

	return account, nil
}

// UpdateProfileLocation stores a user-selected display label. An empty
// normalized value clears the label. The query is scoped to the authenticated
// active account and never accepts or stores device coordinates.
func (r *ProfileRepository) UpdateProfileLocation(
	ctx context.Context,
	userID string,
	locationLabel string,
) (string, error) {
	if r == nil || r.pool == nil {
		return "", errors.New("profile repository database pool is nil")
	}

	normalizedLocation, err := domainprofile.NormalizeProfileLocation(locationLabel)
	if err != nil {
		return "", err
	}

	const query = `
UPDATE public.users
SET profile_location = NULLIF($2, ''),
    updated_at = CASE
        WHEN profile_location IS DISTINCT FROM NULLIF($2, '')
            THEN CURRENT_TIMESTAMP
        ELSE updated_at
    END
WHERE id = $1::uuid
  AND deleted_at IS NULL
  AND status = 'ACTIVE'
RETURNING COALESCE(profile_location, '')
`

	var updatedLocation string
	if err := r.pool.QueryRow(ctx, query, userID, normalizedLocation).Scan(&updatedLocation); err != nil {
		if errors.Is(err, pgx.ErrNoRows) {
			return "", identity.ErrUserNotFound
		}
		return "", fmt.Errorf("update profile location: %w", err)
	}

	return updatedLocation, nil
}

// ChangeProfilePhoto atomically consumes the account's 14-day photo-change
// window. The conditional UPDATE and row lock make concurrent requests safe.
func (r *ProfileRepository) ChangeProfilePhoto(
	ctx context.Context,
	userID string,
) (domainprofile.ProfilePhotoCooldown, error) {
	if r == nil || r.pool == nil {
		return domainprofile.ProfilePhotoCooldown{}, errors.New("profile repository database pool is nil")
	}

	const updateQuery = `
UPDATE public.users
SET profile_photo_changed_at = CURRENT_TIMESTAMP,
    updated_at = CURRENT_TIMESTAMP
WHERE id = $1::uuid
  AND deleted_at IS NULL
  AND status = 'ACTIVE'
  AND (
      profile_photo_changed_at IS NULL
      OR profile_photo_changed_at <= CURRENT_TIMESTAMP - INTERVAL '336 hours'
  )
RETURNING
    CURRENT_TIMESTAMP,
    profile_photo_changed_at,
    profile_photo_changed_at + INTERVAL '336 hours',
    FALSE
`

	state, err := scanProfilePhotoCooldown(r.pool.QueryRow(ctx, updateQuery, userID))
	if err == nil {
		return state, nil
	}
	if !errors.Is(err, pgx.ErrNoRows) {
		return domainprofile.ProfilePhotoCooldown{}, fmt.Errorf("change profile photo cooldown: %w", err)
	}

	const readQuery = `
SELECT
    CURRENT_TIMESTAMP,
    u.profile_photo_changed_at,
    u.profile_photo_changed_at + INTERVAL '336 hours',
    (
        u.profile_photo_changed_at IS NULL
        OR u.profile_photo_changed_at <= CURRENT_TIMESTAMP - INTERVAL '336 hours'
    )
FROM public.users AS u
WHERE u.id = $1::uuid
  AND u.deleted_at IS NULL
  AND u.status = 'ACTIVE'
`

	state, err = scanProfilePhotoCooldown(r.pool.QueryRow(ctx, readQuery, userID))
	if errors.Is(err, pgx.ErrNoRows) {
		return domainprofile.ProfilePhotoCooldown{}, identity.ErrUserNotFound
	}
	if err != nil {
		return domainprofile.ProfilePhotoCooldown{}, fmt.Errorf("read profile photo cooldown: %w", err)
	}
	if state.CanChange {
		return domainprofile.ProfilePhotoCooldown{}, errors.New("profile photo cooldown update was not applied")
	}

	return state, domainprofile.ErrProfilePhotoCooldownActive
}

type profilePhotoCooldownRow interface {
	Scan(dest ...any) error
}

func scanProfilePhotoCooldown(
	row profilePhotoCooldownRow,
) (domainprofile.ProfilePhotoCooldown, error) {
	var (
		state domainprofile.ProfilePhotoCooldown
		changedAt, nextAvailableAt pgtype.Timestamptz
	)
	err := row.Scan(
		&state.ServerNow,
		&changedAt,
		&nextAvailableAt,
		&state.CanChange,
	)
	if err != nil {
		return domainprofile.ProfilePhotoCooldown{}, err
	}
	state.LastChangedAt = timestamptzValue(changedAt)
	state.NextAvailableAt = timestamptzValue(nextAvailableAt)
	return state, nil
}

func timestamptzValue(value pgtype.Timestamptz) *time.Time {
	if !value.Valid {
		return nil
	}
	result := value.Time
	return &result
}

func float8Value(value pgtype.Float8) *float64 {
	if !value.Valid {
		return nil
	}
	result := value.Float64
	return &result
}
