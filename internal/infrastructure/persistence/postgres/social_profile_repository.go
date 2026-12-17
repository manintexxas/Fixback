package postgres

import (
	"context"
	"errors"
	"fmt"

	domainsocial "FB/internal/domain/social"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
)

// SocialProfileRepository deliberately exposes only public profile fields.
// It never selects credentials, email addresses, or location coordinates.
type SocialProfileRepository struct {
	pool *pgxpool.Pool
}

func NewSocialProfileRepository(pool *pgxpool.Pool) *SocialProfileRepository {
	return &SocialProfileRepository{pool: pool}
}

func (r *SocialProfileRepository) FindPublicProfile(
	ctx context.Context,
	viewerID string,
	username string,
) (domainsocial.PublicProfile, bool, error) {
	if r == nil || r.pool == nil {
		return domainsocial.PublicProfile{}, false, errors.New("social profile database pool is nil")
	}

	var (
		profile domainsocial.PublicProfile
		isSelf bool
	)
	err := r.pool.QueryRow(ctx, `
SELECT
    target.username,
    COALESCE(target.profile_location, ''),
    viewer.id = target.id,
    COALESCE(stats.posts_count, 0),
    COALESCE(stats.contributions_count, 0),
    COALESCE(stats.connections_count, 0),
    COALESCE(stats.impact_count, 0)
FROM public.users AS viewer
JOIN public.users AS target
  ON target.username = $2
LEFT JOIN public.user_profile_statistics AS stats
  ON stats.user_id = target.id
WHERE viewer.id = $1::uuid
  AND viewer.status = 'ACTIVE'
  AND viewer.deleted_at IS NULL
  AND target.status = 'ACTIVE'
  AND target.deleted_at IS NULL
`, viewerID, username).Scan(
		&profile.Username,
		&profile.LocationLabel,
		&isSelf,
		&profile.Statistics.Posts,
		&profile.Statistics.Contributions,
		&profile.Statistics.Connections,
		&profile.Statistics.Impact,
	)
	if errors.Is(err, pgx.ErrNoRows) {
		return domainsocial.PublicProfile{}, false, domainsocial.ErrProfileNotFound
	}
	if err != nil {
		return domainsocial.PublicProfile{}, false, fmt.Errorf("find public social profile: %w", err)
	}
	return profile, isSelf, nil
}
