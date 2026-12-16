package postgres

import (
	"context"
	"errors"
	"fmt"

	"FB/internal/domain/identity"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
)

// ProfileRepository reads the identity fields required by the authenticated
// Profile surface. It deliberately does not expose authentication secrets.
type ProfileRepository struct {
	pool *pgxpool.Pool
}

func NewProfileRepository(pool *pgxpool.Pool) *ProfileRepository {
	return &ProfileRepository{pool: pool}
}

func (r *ProfileRepository) FindActiveByID(
	ctx context.Context,
	userID string,
) (identity.User, error) {
	if r == nil || r.pool == nil {
		return identity.User{}, errors.New("profile repository database pool is nil")
	}

	const query = `
SELECT
    id::text,
    username,
    status
FROM public.users
WHERE id = $1::uuid
  AND deleted_at IS NULL
  AND status = 'ACTIVE'
`

	var (
		user   identity.User
		status string
	)

	err := r.pool.QueryRow(ctx, query, userID).Scan(
		&user.ID,
		&user.Username,
		&status,
	)
	if errors.Is(err, pgx.ErrNoRows) {
		return identity.User{}, identity.ErrUserNotFound
	}
	if err != nil {
		return identity.User{}, fmt.Errorf("find active profile account by user ID: %w", err)
	}

	user.Status = identity.AccountStatus(status)
	return user, nil
}
