package postgres

import (
	"context"
	"errors"
	"fmt"
	"time"

	appauth "FB/internal/application/auth"
	domainNotification "FB/internal/domain/notification"
	domainrecovery "FB/internal/domain/accountrecovery"
	"FB/internal/domain/identity"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
	"github.com/jackc/pgx/v5/pgtype"
	"github.com/jackc/pgx/v5/pgxpool"
)

type AccountSettingsRepository struct {
	pool *pgxpool.Pool
}

var _ appauth.AccountSettingsRepository = (*AccountSettingsRepository)(nil)

func NewAccountSettingsRepository(pool *pgxpool.Pool) *AccountSettingsRepository {
	return &AccountSettingsRepository{pool: pool}
}

func (r *AccountSettingsRepository) FindActiveSettingsUser(
	ctx context.Context,
	userID string,
) (appauth.AccountSettingsUser, error) {
	if err := r.validate(); err != nil {
		return appauth.AccountSettingsUser{}, err
	}

	var (
		user appauth.AccountSettingsUser
		lastChanged pgtype.Timestamptz
		serverNow time.Time
	)
	err := r.pool.QueryRow(ctx, `
SELECT
	id::text,
	username,
	password_hash,
	username_last_changed_at,
	clock_timestamp()
FROM public.users
WHERE id = $1::uuid
  AND email_verified_at IS NOT NULL
  AND status = 'ACTIVE'
  AND deleted_at IS NULL
`, userID).Scan(
		&user.ID,
		&user.Username,
		&user.PasswordHash,
		&lastChanged,
		&serverNow,
	)
	if errors.Is(err, pgx.ErrNoRows) {
		return appauth.AccountSettingsUser{}, identity.ErrUserNotFound
	}
	if err != nil {
		return appauth.AccountSettingsUser{}, fmt.Errorf("load account settings user: %w", err)
	}
	if lastChanged.Valid {
		value := lastChanged.Time.UTC()
		user.UsernameLastChangedAt = &value
	}
	user.ServerNow = serverNow.UTC()
	return user, nil
}

func (r *AccountSettingsRepository) ApplyAuthenticatedCredentialChanges(
	ctx context.Context,
	userID string,
	expectedPasswordHash string,
	newUsername *string,
	newPasswordHash *string,
) error {
	if err := r.validate(); err != nil {
		return err
	}
	if expectedPasswordHash == "" || (newUsername == nil && newPasswordHash == nil) {
		return errors.New("invalid authenticated credential update")
	}

	tx, err := r.pool.BeginTx(ctx, pgx.TxOptions{})
	if err != nil {
		return fmt.Errorf("begin account settings credential update: %w", err)
	}
	defer func() { _ = tx.Rollback(ctx) }()

	var (
		currentUsername string
		currentPasswordHash string
		usernameLastChanged pgtype.Timestamptz
		databaseNow time.Time
	)
	err = tx.QueryRow(ctx, `
SELECT
	username,
	password_hash,
	username_last_changed_at,
	clock_timestamp()
FROM public.users
WHERE id = $1::uuid
  AND email_verified_at IS NOT NULL
  AND status = 'ACTIVE'
  AND deleted_at IS NULL
FOR UPDATE
`, userID).Scan(
		&currentUsername,
		&currentPasswordHash,
		&usernameLastChanged,
		&databaseNow,
	)
	if errors.Is(err, pgx.ErrNoRows) {
		return identity.ErrUserNotFound
	}
	if err != nil {
		return fmt.Errorf("lock account settings user: %w", err)
	}
	if currentPasswordHash != expectedPasswordHash {
		return appauth.ErrSettingsCredentialConflict
	}

	if newUsername != nil {
		if *newUsername == currentUsername {
			return domainrecovery.ErrUsernameUnchanged
		}
		if usernameLastChanged.Valid {
			availableAt := usernameLastChanged.Time.Add(14 * 24 * time.Hour)
			if databaseNow.Before(availableAt) {
				return &domainrecovery.UsernameCooldownError{
					NextAvailableAt: availableAt.UTC(),
					ServerNow: databaseNow.UTC(),
				}
			}
		}
	}

	// This short-lived marker is inserted only by the authenticated settings
	// workflow after the current password has been verified. The database
	// credential trigger consumes it in the same transaction as the update.
	if _, err := tx.Exec(ctx, `
INSERT INTO public.auth_account_settings_grants (user_id, expires_at)
VALUES ($1::uuid, clock_timestamp() + INTERVAL '30 seconds')
`, userID); err != nil {
		return fmt.Errorf(
			"authorize account settings credential update: %w",
			mapAccountSettingsPostgresError(err),
		)
	}

	var updatedAt time.Time
	err = tx.QueryRow(ctx, `
UPDATE public.users
SET
	username = COALESCE($2::text, username),
	password_hash = COALESCE($3::text, password_hash),
	username_last_changed_at = CASE
		WHEN $2::text IS NOT NULL THEN clock_timestamp()
		ELSE username_last_changed_at
	END,
	updated_at = clock_timestamp()
WHERE id = $1::uuid
  AND status = 'ACTIVE'
  AND deleted_at IS NULL
RETURNING updated_at
`, userID, newUsername, newPasswordHash).Scan(&updatedAt)
	if err != nil {
		return mapAccountSettingsPostgresError(err)
	}

	if newUsername != nil {
		if err := recordSystemNotification(
			ctx, tx, userID, domainNotification.EventUsernameChanged,
			"username-changed:"+updatedAt.UTC().Format(time.RFC3339Nano),
			"ACCOUNT", userID,
			map[string]string{"old_username": currentUsername, "new_username": *newUsername},
			"",
		); err != nil {
			return err
		}
	}
	if newPasswordHash != nil {
		if err := recordSystemNotification(
			ctx, tx, userID, domainNotification.EventPasswordChanged,
			"password-changed:"+updatedAt.UTC().Format(time.RFC3339Nano),
			"ACCOUNT", userID, map[string]string{}, "",
		); err != nil {
			return err
		}
	}

	if newPasswordHash != nil {
		if _, err := tx.Exec(ctx, `
UPDATE public.refresh_sessions
SET
	revoked_at = clock_timestamp(),
	revocation_reason = 'SECURITY'
WHERE user_id = $1::uuid
  AND revoked_at IS NULL
`, userID); err != nil {
			return fmt.Errorf("revoke refresh sessions after password change: %w", err)
		}
	}

	if err := tx.Commit(ctx); err != nil {
		return fmt.Errorf("commit account settings credential update: %w", err)
	}
	return nil
}

func mapAccountSettingsPostgresError(err error) error {
	var postgresErr *pgconn.PgError
	if errors.As(err, &postgresErr) {
		if postgresErr.Code == "42P01" || postgresErr.Code == "42703" {
			return appauth.ErrSettingsMigrationRequired
		}
		if postgresErr.Code == "23505" && postgresErr.ConstraintName == "users_username_active_uq" {
			return domainrecovery.ErrUsernameAlreadyTaken
		}
	}
	return fmt.Errorf("update account settings credentials: %w", err)
}

func (r *AccountSettingsRepository) validate() error {
	if r == nil || r.pool == nil {
		return errors.New("account settings database pool is nil")
	}
	return nil
}
