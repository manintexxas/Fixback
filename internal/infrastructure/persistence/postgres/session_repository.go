package postgres

import (
	"context"
	"database/sql"
	"errors"
	"fmt"
	"time"

	appauth "FB/internal/application/auth"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
)

type SessionRepository struct {
	pool *pgxpool.Pool
}

func NewSessionRepository(pool *pgxpool.Pool) *SessionRepository {
	return &SessionRepository{pool: pool}
}

func (r *SessionRepository) Create(
	ctx context.Context,
	record appauth.NewSessionRecord,
) error {
	if r == nil || r.pool == nil {
		return errors.New("session repository database pool is nil")
	}

	tx, err := r.pool.BeginTx(ctx, pgx.TxOptions{})
	if err != nil {
		return fmt.Errorf("begin session creation: %w", err)
	}
	defer func() { _ = tx.Rollback(ctx) }()

	var status string
	err = tx.QueryRow(
		ctx,
		`SELECT status
		 FROM public.users
		 WHERE id = $1
		   AND deleted_at IS NULL
		 FOR SHARE`,
		record.UserID,
	).Scan(&status)

	if errors.Is(err, pgx.ErrNoRows) || (err == nil && status != "ACTIVE") {
		return appauth.ErrAccountInactive
	}
	if err != nil {
		return fmt.Errorf("check account before session creation: %w", err)
	}

	_, err = tx.Exec(
		ctx,
		`INSERT INTO public.refresh_sessions (
			id,
			user_id,
			family_id,
			generation,
			token_hash,
			created_at,
			expires_at
		) VALUES ($1, $2, $3, 0, $4, $5, $6)`,
		record.ID,
		record.UserID,
		record.FamilyID,
		record.TokenHash,
		record.CreatedAt,
		record.ExpiresAt,
	)
	if err != nil {
		return fmt.Errorf("insert refresh session: %w", err)
	}

	if err := recordAuthEvent(
		ctx,
		tx,
		record.UserID,
		record.FamilyID,
		"LOGIN_SUCCESS",
		"SUCCESS",
		"",
	); err != nil {
		return fmt.Errorf("record login session event: %w", err)
	}

	if err := tx.Commit(ctx); err != nil {
		return fmt.Errorf("commit session creation: %w", err)
	}

	return nil
}

func (r *SessionRepository) Rotate(
	ctx context.Context,
	currentTokenHash []byte,
	nextID string,
	nextTokenHash []byte,
	now time.Time,
) (appauth.RotationIdentity, error) {
	if r == nil || r.pool == nil {
		return appauth.RotationIdentity{}, errors.New("session repository database pool is nil")
	}

	tx, err := r.pool.BeginTx(ctx, pgx.TxOptions{})
	if err != nil {
		return appauth.RotationIdentity{}, fmt.Errorf("begin refresh rotation: %w", err)
	}
	defer func() { _ = tx.Rollback(ctx) }()

	var userID string
	err = tx.QueryRow(
		ctx,
		`SELECT user_id::text
		 FROM public.refresh_sessions
		 WHERE token_hash = $1`,
		currentTokenHash,
	).Scan(&userID)

	if errors.Is(err, pgx.ErrNoRows) {
		return appauth.RotationIdentity{}, appauth.ErrInvalidRefreshToken
	}
	if err != nil {
		return appauth.RotationIdentity{}, fmt.Errorf("find refresh token owner: %w", err)
	}

	// Serialize session mutations for one account. Logout-all and logout use
	// the same user-first lock order, preventing a concurrent refresh from
	// inserting a fresh generation after account-wide revocation.
	var status string
	accountErr := tx.QueryRow(
		ctx,
		`SELECT status
		 FROM public.users
		 WHERE id = $1
		   AND deleted_at IS NULL
		 FOR UPDATE`,
		userID,
	).Scan(&status)

	var (
		currentID        string
		familyID         string
		generation       int32
		revokedAt        sql.NullTime
		revocationReason sql.NullString
		expiresAt        time.Time
	)

	err = tx.QueryRow(
		ctx,
		`SELECT
			id::text,
			family_id::text,
			generation,
			revoked_at,
			revocation_reason,
			expires_at
		 FROM public.refresh_sessions/
		 WHERE token_hash = $1
		 FOR UPDATE`,
		currentTokenHash,
	).Scan(
		&currentID,
		&familyID,
		&generation,
		&revokedAt,
		&revocationReason,
		&expiresAt,
	)

	if errors.Is(err, pgx.ErrNoRows) {
		return appauth.RotationIdentity{}, appauth.ErrInvalidRefreshToken
	}
	if err != nil {
		return appauth.RotationIdentity{UserID: userID}, fmt.Errorf("lock refresh token: %w", err)
	}

	identity := appauth.RotationIdentity{
		UserID:    userID,
		FamilyID:  familyID,
		ExpiresAt: expiresAt,
	}

	if errors.Is(accountErr, pgx.ErrNoRows) || (accountErr == nil && status != "ACTIVE") {
		_, updateErr := tx.Exec(
			ctx,
			`UPDATE public.refresh_sessions
			 SET revoked_at = $2,
			     revocation_reason = 'ACCOUNT_INACTIVE'
			 WHERE user_id = $1
			   AND revoked_at IS NULL`,
			userID,
			now,
		)
		if updateErr != nil {
			return identity, fmt.Errorf("revoke inactive account sessions: %w", updateErr)
		}

		if commitErr := tx.Commit(ctx); commitErr != nil {
			return identity, fmt.Errorf("commit inactive account revocation: %w", commitErr)
		}

		r.recordAuthEventBestEffort(
			ctx,
			userID,
			familyID,
			"SESSION_REVOKED",
			"FAILURE",
			"ACCOUNT_INACTIVE",
		)

		return identity, appauth.ErrAccountInactive
	}

	if accountErr != nil {
		return identity, fmt.Errorf("check account during refresh: %w", accountErr)
	}

	if revokedAt.Valid {
		if revocationReason.Valid && revocationReason.String == "ROTATED" {
			_, err = tx.Exec(
				ctx,
				`UPDATE public.refresh_sessions
				 SET revoked_at = $2,
				     revocation_reason = 'REUSE_DETECTED'
				 WHERE family_id = $1
				   AND revoked_at IS NULL`,
				familyID,
				now,
			)
			if err != nil {
				return identity, fmt.Errorf("revoke reused session family: %w", err)
			}

			if err := tx.Commit(ctx); err != nil {
				return identity, fmt.Errorf("commit reused session revocation: %w", err)
			}

			r.recordAuthEventBestEffort(
				ctx,
				userID,
				familyID,
				"REFRESH_REUSE_DETECTED",
				"FAILURE",
				"TOKEN_REUSE",
			)

			return identity, appauth.ErrRefreshTokenReuse
		}

		return identity, appauth.ErrInvalidRefreshToken
	}

	if !now.Before(expiresAt) {
		_, updateErr := tx.Exec(ctx, `
UPDATE public.refresh_sessions
SET revoked_at = $2,
    revocation_reason = 'EXPIRED'
WHERE id = $1
  AND revoked_at IS NULL
`, currentID, now)
		if updateErr != nil {
			return identity, fmt.Errorf("revoke expired refresh session: %w", updateErr)
		}
		if commitErr := tx.Commit(ctx); commitErr != nil {
			return identity, fmt.Errorf("commit expired refresh session: %w", commitErr)
		}
		return identity, appauth.ErrInvalidRefreshToken
	}

	if generation == int32(^uint32(0)>>1) {
		return identity, errors.New("refresh session generation is exhausted")
	}

	// Revoke the current generation first, but do not set replaced_by_id yet.
	// The replacement row does not exist at this point, and the self-referencing
	// foreign key is immediate (NOT DEFERRABLE) in the current schema.
	// The successor is inserted next, then linked before this transaction commits.
	command, err := tx.Exec(
		ctx,
		`UPDATE public.refresh_sessions
		 SET revoked_at = $2,
		     revocation_reason = 'ROTATED',
		     last_used_at = $2
		 WHERE id = $1
		   AND revoked_at IS NULL`,
		currentID,
		now,
	)
	if err != nil {
		return identity, fmt.Errorf("mark old refresh token as rotated: %w", err)
	}
	if command.RowsAffected() != 1 {
		return identity, appauth.ErrInvalidRefreshToken
	}

	_, err = tx.Exec(
		ctx,
		`INSERT INTO public.refresh_sessions (
			id,
			user_id,
			family_id,
			generation,
			token_hash,
			created_at,
			expires_at
		) VALUES ($1, $2, $3, $4, $5, $6, $7)`,
		nextID,
		userID,
		familyID,
		generation+1,
		nextTokenHash,
		now,
		expiresAt,
	)
	if err != nil {
		return identity, fmt.Errorf("insert rotated refresh token: %w", err)
	}

	// The replacement row now exists, so the immediate self-referencing
	// foreign key can be satisfied without weakening the database constraint.
	linkCommand, err := tx.Exec(
		ctx,
		`UPDATE public.refresh_sessions
		 SET replaced_by_id = $2
		 WHERE id = $1
		   AND revoked_at IS NOT NULL
		   AND revocation_reason = 'ROTATED'
		   AND replaced_by_id IS NULL`,
		currentID,
		nextID,
	)
	if err != nil {
		return identity, fmt.Errorf("link rotated refresh token to successor: %w", err)
	}
	if linkCommand.RowsAffected() != 1 {
		return identity, errors.New("rotated refresh token successor link was not persisted")
	}

	if err := recordAuthEvent(
		ctx,
		tx,
		userID,
		familyID,
		"REFRESH_SUCCESS",
		"SUCCESS",
		"",
	); err != nil {
		return identity, fmt.Errorf("record refresh event: %w", err)
	}

	if err := tx.Commit(ctx); err != nil {
		return identity, fmt.Errorf("commit refresh rotation: %w", err)
	}

	return identity, nil
}

func (r *SessionRepository) RevokeByTokenHash(
	ctx context.Context,
	tokenHash []byte,
	now time.Time,
) error {
	if r == nil || r.pool == nil {
		return errors.New("session repository database pool is nil")
	}

	tx, err := r.pool.BeginTx(ctx, pgx.TxOptions{})
	if err != nil {
		return fmt.Errorf("begin session logout: %w", err)
	}
	defer func() { _ = tx.Rollback(ctx) }()

	var userID string
	err = tx.QueryRow(
		ctx,
		`SELECT user_id::text
		 FROM public.refresh_sessions
		 WHERE token_hash = $1`,
		tokenHash,
	).Scan(&userID)

	if errors.Is(err, pgx.ErrNoRows) {
		return tx.Commit(ctx)
	}
	if err != nil {
		return fmt.Errorf("find session owner for logout: %w", err)
	}

	var lockedUserID string
	err = tx.QueryRow(
		ctx,
		`SELECT id::text FROM public.users WHERE id = $1 FOR UPDATE`,
		userID,
	).Scan(&lockedUserID)

	if errors.Is(err, pgx.ErrNoRows) {
		return tx.Commit(ctx)
	}
	if err != nil {
		return fmt.Errorf("lock user for logout: %w", err)
	}

	var (
		familyID         string
		revokedAt        sql.NullTime
		revocationReason sql.NullString
	)

	err = tx.QueryRow(
		ctx,
		`SELECT family_id::text, revoked_at, revocation_reason
		 FROM public.refresh_sessions
		 WHERE token_hash = $1
		 FOR UPDATE`,
		tokenHash,
	).Scan(&familyID, &revokedAt, &revocationReason)

	if errors.Is(err, pgx.ErrNoRows) {
		return tx.Commit(ctx)
	}
	if err != nil {
		return fmt.Errorf("lock session for logout: %w", err)
	}

	if revokedAt.Valid && (!revocationReason.Valid || revocationReason.String != "ROTATED") {
		return tx.Commit(ctx)
	}

	revocationCode := "LOGOUT"
	eventType := "LOGOUT"
	reasonCode := ""

	if revokedAt.Valid && revocationReason.Valid && revocationReason.String == "ROTATED" {
		revocationCode = "REUSE_DETECTED"
		eventType = "REFRESH_REUSE_DETECTED"
		reasonCode = "TOKEN_REUSE"
	}

	command, err := tx.Exec(
		ctx,
		`UPDATE public.refresh_sessions
		 SET revoked_at = $2,
		     revocation_reason = $3
		 WHERE family_id = $1
		   AND revoked_at IS NULL`,
		familyID,
		now,
		revocationCode,
	)
	if err != nil {
		return fmt.Errorf("revoke session family: %w", err)
	}

	revoked := command.RowsAffected() > 0

	if err := tx.Commit(ctx); err != nil {
		return fmt.Errorf("commit session logout: %w", err)
	}

	if revoked {
		eventResult := "SUCCESS"
		if eventType == "REFRESH_REUSE_DETECTED" {
			eventResult = "FAILURE"
		}

		r.recordAuthEventBestEffort(
			ctx,
			userID,
			familyID,
			eventType,
			eventResult,
			reasonCode,
		)
	}

	return nil
}

func (r *SessionRepository) RevokeAll(
	ctx context.Context,
	userID string,
	now time.Time,
) error {
	if r == nil || r.pool == nil {
		return errors.New("session repository database pool is nil")
	}

	tx, err := r.pool.BeginTx(ctx, pgx.TxOptions{})
	if err != nil {
		return fmt.Errorf("begin logout all: %w", err)
	}
	defer func() { _ = tx.Rollback(ctx) }()

	var lockedUserID string
	err = tx.QueryRow(
		ctx,
		`SELECT id::text FROM public.users WHERE id = $1 FOR UPDATE`,
		userID,
	).Scan(&lockedUserID)

	if errors.Is(err, pgx.ErrNoRows) {
		return tx.Commit(ctx)
	}
	if err != nil {
		return fmt.Errorf("lock user for logout all: %w", err)
	}

	_, err = tx.Exec(
		ctx,
		`UPDATE public.refresh_sessions
		 SET revoked_at = $2,
		     revocation_reason = 'LOGOUT_ALL'
		 WHERE user_id = $1
		   AND revoked_at IS NULL`,
		userID,
		now,
	)
	if err != nil {
		return fmt.Errorf("revoke all user sessions: %w", err)
	}

	if err := tx.Commit(ctx); err != nil {
		return fmt.Errorf("commit logout all: %w", err)
	}

	r.recordAuthEventBestEffort(ctx, userID, "", "LOGOUT_ALL", "SUCCESS", "")

	return nil
}

func (r *SessionRepository) recordAuthEventBestEffort(
	ctx context.Context,
	userID string,
	familyID string,
	eventType string,
	result string,
	reasonCode string,
) {
	if r == nil || r.pool == nil {
		return
	}

	auditCtx, cancel := context.WithTimeout(context.WithoutCancel(ctx), 2*time.Second)
	defer cancel()

	var nullableFamilyID any
	if familyID != "" {
		nullableFamilyID = familyID
	}

	var nullableReason any
	if reasonCode != "" {
		nullableReason = reasonCode
	}

	_, _ = r.pool.Exec(
		auditCtx,
		`INSERT INTO public.auth_events (
			id,
			user_id,
			session_family_id,
			event_type,
			result,
			reason_code
		) VALUES (gen_random_uuid(), $1, $2, $3, $4, $5)`,
		userID,
		nullableFamilyID,
		eventType,
		result,
		nullableReason,
	)
}

func recordAuthEvent(
	ctx context.Context,
	tx pgx.Tx,
	userID string,
	familyID string,
	eventType string,
	result string,
	reasonCode string,
) error {
	var nullableFamilyID any
	if familyID != "" {
		nullableFamilyID = familyID
	}

	var nullableReason any
	if reasonCode != "" {
		nullableReason = reasonCode
	}

	_, err := tx.Exec(
		ctx,
		`INSERT INTO public.auth_events (
			id,
			user_id,
			session_family_id,
			event_type,
			result,
			reason_code
		) VALUES (gen_random_uuid(), $1, $2, $3, $4, $5)`,
		userID,
		nullableFamilyID,
		eventType,
		result,
		nullableReason,
	)

	return err
}
