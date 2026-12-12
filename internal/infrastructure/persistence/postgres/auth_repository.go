package postgres

import (
	"context"
	"errors"
	"fmt"

	"FB/internal/domain/identity"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
)

type AuthRepository struct {
	pool *pgxpool.Pool
}

func NewAuthRepository(pool *pgxpool.Pool) *AuthRepository {
	return &AuthRepository{
		pool: pool,
	}
}

func (r *AuthRepository) FindByUsername(
	ctx context.Context,
	username string,
) (identity.User, error) {
	if r == nil || r.pool == nil {
		return identity.User{}, errors.New("auth repository database pool is nil")
	}

	const query = `
    SELECT
        id::text,
        username,
        password_hash,
        status
    FROM public.users
    WHERE LOWER(username COLLATE "C") =
          LOWER($1::text COLLATE "C")
      AND deleted_at IS NULL
`

	var (
		user   identity.User
		status string
	)

	err := r.pool.QueryRow(
		ctx,
		query,
		username,
	).Scan(
		&user.ID,
		&user.Username,
		&user.PasswordHash,
		&status,
	)

	if errors.Is(err, pgx.ErrNoRows) {
		return identity.User{}, identity.ErrUserNotFound
	}

	if err != nil {
		return identity.User{}, fmt.Errorf(
			"find user by username: %w",
			err,
		)
	}

	user.Status = identity.AccountStatus(status)

	return user, nil
}
