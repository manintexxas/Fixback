package postgres

import (
	"context"
	"errors"
	"fmt"
	"time"

	domainprofile "FB/internal/domain/profile"
	domainNotification "FB/internal/domain/notification"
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
    u.profile_location_changed_at,
    u.profile_location_changed_at + INTERVAL '336 hours',
    (
        u.profile_location_changed_at IS NULL
        OR u.profile_location_changed_at <= CURRENT_TIMESTAMP - INTERVAL '336 hours'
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
		locationChangedAt, locationNextAvailableAt pgtype.Timestamptz
		locationCanChange bool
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
		&locationChangedAt,
		&locationNextAvailableAt,
		&locationCanChange,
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
	account.LocationCooldown = domainprofile.ProfileLocationCooldown{
		ServerNow:       serverNow,
		LastChangedAt:   timestamptzValue(locationChangedAt),
		NextAvailableAt: timestamptzValue(locationNextAvailableAt),
		CanChange:       locationCanChange,
	}

	account.Statistics.Posts.SeasonBaseline = float8Value(postsBaseline)
	account.Statistics.Contributions.SeasonBaseline = float8Value(contributionsBaseline)
	account.Statistics.Connections.SeasonBaseline = float8Value(connectionsBaseline)
	account.Statistics.Impact.SeasonBaseline = float8Value(impactBaseline)

	return account, nil
}

// UpdateProfileLocation stores a user-selected display label and consumes a
// server-authoritative 336-hour cooldown only when the label actually changes.
// The user row is locked before checking the database clock, so concurrent
// requests cannot both pass the cooldown. Device coordinates are never stored.
func (r *ProfileRepository) UpdateProfileLocation(
	ctx context.Context,
	userID string,
	locationLabel string,
) (domainprofile.ProfileLocationUpdate, error) {
	if r == nil || r.pool == nil {
		return domainprofile.ProfileLocationUpdate{}, errors.New("profile repository database pool is nil")
	}

	normalizedLocation, err := domainprofile.NormalizeProfileLocation(locationLabel)
	if err != nil {
		return domainprofile.ProfileLocationUpdate{}, err
	}

	tx, err := r.pool.BeginTx(ctx, pgx.TxOptions{})
	if err != nil {
		return domainprofile.ProfileLocationUpdate{}, fmt.Errorf("begin profile location update: %w", err)
	}
	defer func() { _ = tx.Rollback(ctx) }()

	var (
		currentLocation string
		changedAt       pgtype.Timestamptz
		serverNow       time.Time
	)
	const lockQuery = `
SELECT
    COALESCE(profile_location, ''),
    profile_location_changed_at,
    clock_timestamp()
FROM public.users
WHERE id = $1::uuid
  AND deleted_at IS NULL
  AND status = 'ACTIVE'
FOR UPDATE
`
	if err := tx.QueryRow(ctx, lockQuery, userID).Scan(
		&currentLocation,
		&changedAt,
		&serverNow,
	); err != nil {
		if errors.Is(err, pgx.ErrNoRows) {
			return domainprofile.ProfileLocationUpdate{}, identity.ErrUserNotFound
		}
		return domainprofile.ProfileLocationUpdate{}, fmt.Errorf("lock profile location account: %w", err)
	}

	cooldown := domainprofile.ProfileLocationCooldown{
		ServerNow:     serverNow.UTC(),
		LastChangedAt: timestamptzValue(changedAt),
		CanChange:     true,
	}
	if cooldown.LastChangedAt != nil {
		nextAvailableAt := cooldown.LastChangedAt.Add(domainprofile.ProfileLocationCooldownDuration)
		cooldown.NextAvailableAt = &nextAvailableAt
		cooldown.CanChange = !serverNow.Before(nextAvailableAt)
	}
	current := domainprofile.ProfileLocationUpdate{
		LocationLabel:    currentLocation,
		LocationCooldown: cooldown,
	}

	// Re-submitting the current label is an idempotent no-op. It neither
	// consumes nor extends the cooldown, even while a prior change is active.
	if currentLocation == normalizedLocation {
		return current, nil
	}
	if !cooldown.CanChange {
		return current, domainprofile.ErrProfileLocationCooldownActive
	}

	const updateQuery = `
UPDATE public.users
SET profile_location = NULLIF($2, ''),
    profile_location_changed_at = clock_timestamp(),
    updated_at = clock_timestamp()
WHERE id = $1::uuid
  AND deleted_at IS NULL
  AND status = 'ACTIVE'
RETURNING
    COALESCE(profile_location, ''),
    profile_location_changed_at,
    clock_timestamp()
`
	var (
		updatedLocation  string
		updatedAt        time.Time
		updatedServerNow time.Time
	)
	if err := tx.QueryRow(ctx, updateQuery, userID, normalizedLocation).Scan(
		&updatedLocation,
		&updatedAt,
		&updatedServerNow,
	); err != nil {
		if errors.Is(err, pgx.ErrNoRows) {
			return domainprofile.ProfileLocationUpdate{}, identity.ErrUserNotFound
		}
		return domainprofile.ProfileLocationUpdate{}, fmt.Errorf("update profile location: %w", err)
	}

	nextAvailableAt := updatedAt.Add(domainprofile.ProfileLocationCooldownDuration)
	if err := recordSystemNotification(
		ctx, tx, userID, domainNotification.EventProfileLocationUpdated,
		"profile-location-updated:"+updatedAt.UTC().Format(time.RFC3339Nano),
		"PROFILE", userID, map[string]string{"location_label": updatedLocation}, "",
	); err != nil {
		return domainprofile.ProfileLocationUpdate{}, err
	}
	result := domainprofile.ProfileLocationUpdate{
		LocationLabel: updatedLocation,
		LocationCooldown: domainprofile.ProfileLocationCooldown{
			ServerNow:       updatedServerNow.UTC(),
			LastChangedAt:   timePointerUTC(updatedAt),
			NextAvailableAt: timePointerUTC(nextAvailableAt),
			CanChange:       false,
		},
	}
	if err := tx.Commit(ctx); err != nil {
		return domainprofile.ProfileLocationUpdate{}, fmt.Errorf("commit profile location update: %w", err)
	}
	return result, nil
}

func timePointerUTC(value time.Time) *time.Time {
	result := value.UTC()
	return &result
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

	tx, err := r.pool.BeginTx(ctx, pgx.TxOptions{})
	if err != nil {
		return domainprofile.ProfilePhotoCooldown{}, fmt.Errorf("begin profile photo cooldown update: %w", err)
	}
	defer func() { _ = tx.Rollback(ctx) }()

	const updateQuery = `
UPDATE public.users
SET profile_photo_changed_at = clock_timestamp(),
    updated_at = clock_timestamp()
WHERE id = $1::uuid
  AND deleted_at IS NULL
  AND status = 'ACTIVE'
  AND (
      profile_photo_changed_at IS NULL
      OR profile_photo_changed_at <= clock_timestamp() - INTERVAL '336 hours'
  )
RETURNING
    clock_timestamp(),
    profile_photo_changed_at,
    profile_photo_changed_at + INTERVAL '336 hours',
    FALSE
`

	state, err := scanProfilePhotoCooldown(tx.QueryRow(ctx, updateQuery, userID))
	if err == nil {
		changedAt := state.LastChangedAt
		if changedAt == nil {
			return domainprofile.ProfilePhotoCooldown{}, errors.New("profile photo update timestamp is missing")
		}
		if err := recordSystemNotification(
			ctx, tx, userID, domainNotification.EventProfilePhotoUpdated,
			"profile-photo-updated:"+changedAt.UTC().Format(time.RFC3339Nano),
			"PROFILE", userID, map[string]any{}, "",
		); err != nil {
			return domainprofile.ProfilePhotoCooldown{}, err
		}
		if err := tx.Commit(ctx); err != nil {
			return domainprofile.ProfilePhotoCooldown{}, fmt.Errorf("commit profile photo update: %w", err)
		}
		return state, nil
	}
	if !errors.Is(err, pgx.ErrNoRows) {
		return domainprofile.ProfilePhotoCooldown{}, fmt.Errorf("change profile photo cooldown: %w", err)
	}

	const readQuery = `
SELECT
    clock_timestamp(),
    u.profile_photo_changed_at,
    u.profile_photo_changed_at + INTERVAL '336 hours',
    (
        u.profile_photo_changed_at IS NULL
        OR u.profile_photo_changed_at <= clock_timestamp() - INTERVAL '336 hours'
    )
FROM public.users AS u
WHERE u.id = $1::uuid
  AND u.deleted_at IS NULL
  AND u.status = 'ACTIVE'
`

	state, err = scanProfilePhotoCooldown(tx.QueryRow(ctx, readQuery, userID))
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
