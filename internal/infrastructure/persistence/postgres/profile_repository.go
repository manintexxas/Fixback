package postgres

import (
	"context"
	"errors"
	"fmt"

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
		postsBaseline, contributionsBaseline pgtype.Float8
		connectionsBaseline, impactBaseline pgtype.Float8
	)

	err := r.pool.QueryRow(ctx, query, userID).Scan(
		&account.UserID,
		&account.Username,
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

	account.Statistics.Posts.SeasonBaseline = float8Value(postsBaseline)
	account.Statistics.Contributions.SeasonBaseline = float8Value(contributionsBaseline)
	account.Statistics.Connections.SeasonBaseline = float8Value(connectionsBaseline)
	account.Statistics.Impact.SeasonBaseline = float8Value(impactBaseline)

	return account, nil
}

func float8Value(value pgtype.Float8) *float64 {
	if !value.Valid {
		return nil
	}
	result := value.Float64
	return &result
}
