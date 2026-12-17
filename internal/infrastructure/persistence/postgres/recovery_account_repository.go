package postgres

import (
	"context"
	"crypto/hmac"
	"errors"
	"fmt"
	"strings"
	"time"

	appauth "FB/internal/application/auth"
	domainrecovery "FB/internal/domain/accountrecovery"
	domainNotification "FB/internal/domain/notification"
	"FB/internal/domain/identity"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
	"github.com/jackc/pgx/v5/pgtype"
	"github.com/jackc/pgx/v5/pgxpool"
)

type RecoveryAccountRepository struct {
	pool *pgxpool.Pool
}

var _ appauth.RecoveryAccountRepository = (*RecoveryAccountRepository)(nil)

func NewRecoveryAccountRepository(pool *pgxpool.Pool) *RecoveryAccountRepository {
	return &RecoveryAccountRepository{pool: pool}
}

func (r *RecoveryAccountRepository) FindActiveByEmail(ctx context.Context, email string) (domainrecovery.Account, error) {
	if err := r.validate(); err != nil {
		return domainrecovery.Account{}, err
	}
	return scanRecoveryAccount(r.pool.QueryRow(ctx, recoveryAccountSelect+`
WHERE email = $1
  AND email_verified_at IS NOT NULL
  AND status = 'ACTIVE'
  AND deleted_at IS NULL
`, email))
}

func (r *RecoveryAccountRepository) FindActiveByID(ctx context.Context, userID string) (domainrecovery.Account, error) {
	if err := r.validate(); err != nil {
		return domainrecovery.Account{}, err
	}
	return scanRecoveryAccount(r.pool.QueryRow(ctx, recoveryAccountSelect+`
WHERE id = $1::uuid
  AND email_verified_at IS NOT NULL
  AND status = 'ACTIVE'
  AND deleted_at IS NULL
`, userID))
}

const recoveryAccountSelect = `
SELECT
	id::text,
	email,
	username,
	status,
	email_verified_at,
	username_last_changed_at,
	clock_timestamp()
FROM public.users
`

func (r *RecoveryAccountRepository) ApplyCredentialChanges(
	ctx context.Context,
	command appauth.RecoveryCredentialUpdate,
) (domainrecovery.Account, error) {
	if err := r.validate(); err != nil {
		return domainrecovery.Account{}, err
	}
	auth := command.Authorization
	if auth.GrantID == "" || auth.UserID == "" || auth.Email == "" || len(auth.Digest) != 32 {
		return domainrecovery.Account{}, domainrecovery.ErrInvalidGrantRequest
	}
	if command.NewUsername == nil && command.NewPasswordHash == nil {
		return domainrecovery.Account{}, domainrecovery.ErrInvalidRecoveryRequest
	}
	if command.NewPasswordHash != nil && *command.NewPasswordHash == "" {
		return domainrecovery.Account{}, domainrecovery.ErrInvalidPassword
	}

	tx, err := r.pool.BeginTx(ctx, pgx.TxOptions{})
	if err != nil {
		return domainrecovery.Account{}, fmt.Errorf("begin recovery credential update: %w", err)
	}
	defer func() { _ = tx.Rollback(ctx) }()

	// Match the user-first lock order used by session rotation and logout.
	// The active grant is locked second and consumed by the database trigger.
	account, err := scanRecoveryAccount(tx.QueryRow(ctx, recoveryAccountSelect+`
WHERE id = $1::uuid
  AND email = $2
  AND email_verified_at IS NOT NULL
  AND status = 'ACTIVE'
  AND deleted_at IS NULL
FOR UPDATE
`, auth.UserID, auth.Email))
	if err != nil {
		if errors.Is(err, domainrecovery.ErrRecoveryAccountNotFound) {
			return domainrecovery.Account{}, domainrecovery.ErrGrantNotFound
		}
		return domainrecovery.Account{}, fmt.Errorf("lock recovery account: %w", err)
	}

	var (
		persistedDigest []byte
		grantStatus string
		grantValid bool
	)
	err = tx.QueryRow(ctx, `
SELECT grant_digest, status, expires_at > clock_timestamp()
FROM public.auth_account_recovery_grants
WHERE id = $1::uuid
  AND user_id = $2::uuid
  AND email = $3
FOR UPDATE
`, auth.GrantID, auth.UserID, auth.Email).Scan(&persistedDigest, &grantStatus, &grantValid)
	if errors.Is(err, pgx.ErrNoRows) {
		return domainrecovery.Account{}, domainrecovery.ErrGrantNotFound
	}
	if err != nil {
		return domainrecovery.Account{}, fmt.Errorf("lock recovery grant: %w", err)
	}
	if grantStatus != "ACTIVE" || !hmac.Equal(persistedDigest, auth.Digest) {
		return domainrecovery.Account{}, domainrecovery.ErrGrantNotFound
	}
	if !grantValid {
		return domainrecovery.Account{}, domainrecovery.ErrGrantExpired
	}
	if command.NewUsername != nil && *command.NewUsername == account.Username {
		return domainrecovery.Account{}, domainrecovery.ErrUsernameUnchanged
	}
	if command.NewUsername != nil && account.UsernameLastChangedAt != nil {
		// Read the database clock after obtaining the user's FOR UPDATE lock.
		// The 14-day window therefore cannot be bypassed with device time or
		// by racing two recovery requests.
		var databaseNow time.Time
		if err := tx.QueryRow(ctx, `SELECT clock_timestamp()`).Scan(&databaseNow); err != nil {
			return domainrecovery.Account{}, fmt.Errorf("read database clock for username cooldown: %w", err)
		}
		availableAt := account.UsernameLastChangedAt.Add(14 * 24 * time.Hour)
		if databaseNow.Before(availableAt) {
			return domainrecovery.Account{}, &domainrecovery.UsernameCooldownError{
				NextAvailableAt: availableAt,
				ServerNow:       databaseNow.UTC(),
			}
		}
	}

	var updatedAt time.Time
	err = tx.QueryRow(ctx, `
UPDATE public.users
SET
	username = COALESCE($2, username),
	password_hash = COALESCE($3, password_hash),
	username_last_changed_at = CASE
		WHEN $2::text IS NOT NULL THEN clock_timestamp()
		ELSE username_last_changed_at
	END,
	updated_at = clock_timestamp()
WHERE id = $1::uuid
  AND status = 'ACTIVE'
  AND deleted_at IS NULL
RETURNING updated_at
`, auth.UserID, command.NewUsername, command.NewPasswordHash).Scan(&updatedAt)
	if err != nil {
		return domainrecovery.Account{}, mapRecoveryAccountPostgresError(err)
	}

	if command.NewUsername != nil {
		if err := recordSystemNotification(
			ctx, tx, auth.UserID, domainNotification.EventUsernameChanged,
			"username-changed:"+updatedAt.UTC().Format(time.RFC3339Nano),
			"ACCOUNT", auth.UserID,
			map[string]string{"old_username": account.Username, "new_username": *command.NewUsername},
			"",
		); err != nil {
			return domainrecovery.Account{}, err
		}
	}
	if command.NewPasswordHash != nil {
		if err := recordSystemNotification(
			ctx, tx, auth.UserID, domainNotification.EventPasswordChanged,
			"password-changed:"+updatedAt.UTC().Format(time.RFC3339Nano),
			"ACCOUNT", auth.UserID, map[string]string{}, "",
		); err != nil {
			return domainrecovery.Account{}, err
		}
	}

	// Password recovery revokes every active refresh-token family on every
	// device. This runs in the same transaction as the credential update.
	if command.NewPasswordHash != nil {
		_, err = tx.Exec(ctx, `
UPDATE public.refresh_sessions
SET
	revoked_at = clock_timestamp(),
	revocation_reason = 'SECURITY'
WHERE user_id = $1::uuid
  AND revoked_at IS NULL
`, auth.UserID)
		if err != nil {
			return domainrecovery.Account{}, fmt.Errorf("revoke refresh sessions after password recovery: %w", err)
		}
	}

	updated, err := scanRecoveryAccount(tx.QueryRow(ctx, recoveryAccountSelect+`
WHERE id = $1::uuid
`, auth.UserID))
	if err != nil {
		return domainrecovery.Account{}, fmt.Errorf("load updated recovery account: %w", err)
	}
	if err := tx.Commit(ctx); err != nil {
		return domainrecovery.Account{}, fmt.Errorf("commit recovery credential update: %w", err)
	}
	return updated, nil
}

func scanRecoveryAccount(row pgx.Row) (domainrecovery.Account, error) {
	var (
		account domainrecovery.Account
		status string
		verified        pgtype.Timestamptz
		usernameChanged pgtype.Timestamptz
		serverNow       pgtype.Timestamptz
	)
	err := row.Scan(
		&account.ID,
		&account.Email,
		&account.Username,
		&status,
		&verified,
		&usernameChanged,
		&serverNow,
	)
	if errors.Is(err, pgx.ErrNoRows) {
		return domainrecovery.Account{}, domainrecovery.ErrRecoveryAccountNotFound
	}
	if err != nil {
		return domainrecovery.Account{}, fmt.Errorf("scan recovery account: %w", err)
	}
	if !verified.Valid || !serverNow.Valid || account.ID == "" || account.Email == "" || account.Username == "" {
		return domainrecovery.Account{}, domainrecovery.ErrRecoveryAccountNotFound
	}
	account.Status = identity.AccountStatus(status)
	account.EmailVerifiedAt = verified.Time.UTC()
	account.ServerNow = serverNow.Time.UTC()
	if usernameChanged.Valid {
		value := usernameChanged.Time.UTC()
		account.UsernameLastChangedAt = &value
	}
	return account, nil
}

func mapRecoveryAccountPostgresError(err error) error {
	var postgresErr *pgconn.PgError
	if errors.As(err, &postgresErr) {
		if postgresErr.Code == "23505" && postgresErr.ConstraintName == "users_username_active_uq" {
			return domainrecovery.ErrUsernameAlreadyTaken
		}
		if postgresErr.Code == "23514" && strings.Contains(postgresErr.Message, "Credential update requires an active account recovery grant") {
			return domainrecovery.ErrGrantNotFound
		}
	}
	return fmt.Errorf("update recovery account credentials: %w", err)
}

func (r *RecoveryAccountRepository) validate() error {
	if r == nil || r.pool == nil {
		return errors.New("recovery account database pool is nil")
	}
	return nil
}
