package postgres

import (
	"context"
	"errors"
	"fmt"
	"time"

	"FB/internal/domain/identity"
	domainpost "FB/internal/domain/post"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgtype"
	"github.com/jackc/pgx/v5/pgxpool"
)

type PostRepository struct {
	pool *pgxpool.Pool
}

func NewPostRepository(pool *pgxpool.Pool) *PostRepository {
	return &PostRepository{pool: pool}
}

// CreateDraft inserts a draft only for an active account. A per-author request
// key makes retries safe when a client cannot tell whether the first response
// was received.
func (r *PostRepository) CreateDraft(
	ctx context.Context,
	authorID string,
	clientRequestID string,
	body *string,
) (domainpost.Post, error) {
	if r == nil || r.pool == nil {
		return domainpost.Post{}, errors.New("post repository database pool is nil")
	}

	var bodyValue any
	if body != nil {
		bodyValue = *body
	}

	const insertQuery = `
INSERT INTO public.posts (
    author_id,
    client_request_id,
    body
)
SELECT
    u.id,
    $2,
    NULLIF($3::text, '')
FROM public.users AS u
WHERE u.id = $1::uuid
  AND u.deleted_at IS NULL
  AND u.status = 'ACTIVE'
ON CONFLICT (author_id, client_request_id) DO NOTHING
RETURNING
    id::text,
    author_id::text,
    body,
    status,
    created_at,
    updated_at
`

	created, err := scanPost(r.pool.QueryRow(
		ctx,
		insertQuery,
		authorID,
		clientRequestID,
		bodyValue,
	))
	if err == nil {
		return created, nil
	}
	if !errors.Is(err, pgx.ErrNoRows) {
		return domainpost.Post{}, fmt.Errorf("create post draft: %w", err)
	}

	// No INSERT row means either the account is no longer active or this
	// idempotency key has already been used. Resolve the latter first.
	const existingQuery = `
SELECT
    p.id::text,
    p.author_id::text,
    p.body,
    p.status,
    p.created_at,
    p.updated_at
FROM public.posts AS p
JOIN public.users AS u
    ON u.id = p.author_id
WHERE p.author_id = $1::uuid
  AND p.client_request_id = $2
  AND u.deleted_at IS NULL
  AND u.status = 'ACTIVE'
`

	existing, err := scanPost(r.pool.QueryRow(
		ctx,
		existingQuery,
		authorID,
		clientRequestID,
	))
	if errors.Is(err, pgx.ErrNoRows) {
		return domainpost.Post{}, identity.ErrUserNotFound
	}
	if err != nil {
		return domainpost.Post{}, fmt.Errorf("read existing post draft: %w", err)
	}
	if !samePostBody(existing.Body, body) {
		return domainpost.Post{}, domainpost.ErrIdempotencyConflict
	}

	return existing, nil
}

type postRowScanner interface {
	Scan(dest ...any) error
}

func scanPost(row postRowScanner) (domainpost.Post, error) {
	var (
		post       domainpost.Post
		body       pgtype.Text
		status     string
		createdAt  time.Time
		updatedAt  time.Time
	)

	if err := row.Scan(
		&post.ID,
		&post.AuthorID,
		&body,
		&status,
		&createdAt,
		&updatedAt,
	); err != nil {
		return domainpost.Post{}, err
	}

	if body.Valid {
		value := body.String
		post.Body = &value
	}
	post.Status = domainpost.Status(status)
	post.CreatedAt = createdAt.UTC()
	post.UpdatedAt = updatedAt.UTC()

	return post, nil
}

func samePostBody(left, right *string) bool {
	if left == nil || right == nil {
		return left == nil && right == nil
	}
	return *left == *right
}
