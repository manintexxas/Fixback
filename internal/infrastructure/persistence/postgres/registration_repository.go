package postgres

import (
	"context"
	"crypto/hmac"
	"errors"
	"fmt"
	"time"

	appauth "FB/internal/application/auth"
	"FB/internal/domain/identity"
	domainregistration "FB/internal/domain/registration"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
	"github.com/jackc/pgx/v5/pgxpool"
)

type RegistrationRepository struct {
	pool *pgxpool.Pool
}

var _ appauth.RegistrationRepository = (*RegistrationRepository)(nil)

func NewRegistrationRepository(pool *pgxpool.Pool) *RegistrationRepository {
	return &RegistrationRepository{pool: pool}
}

func (r *RegistrationRepository) IsEmailAvailable(ctx context.Context, email string) (bool, error) {
	if err := r.validate(); err != nil {
		return false, err
	}
	if email == "" || identity.NormalizeEmail(email) != email || identity.ValidateEmailSyntax(email) != nil {
		return false, domainregistration.ErrInvalidRegistrationRequest
	}

	var available bool
	err := r.pool.QueryRow(ctx, `
SELECT NOT EXISTS (
	SELECT 1
	FROM public.users
	WHERE lower(email) = $1
	  AND deleted_at IS NULL
)`, email).Scan(&available)
	if err != nil {
		return false, fmt.Errorf("check registered email availability: %w", err)
	}
	return available, nil
}

func (r *RegistrationRepository) CreateWithGrant(
	ctx context.Context,
	command appauth.CreateRegisteredAccountCommand,
) (identity.User, error) {
	if err := r.validate(); err != nil {
		return identity.User{}, err
	}
	if err := validateRegisteredAccountCommand(command); err != nil {
		return identity.User{}, err
	}

	tx, err := r.pool.BeginTx(ctx, pgx.TxOptions{})
	if err != nil {
		return identity.User{}, fmt.Errorf(
			"begin registered account creation: %w",
			err,
		)
	}
	defer rollbackOTPTransaction(ctx, tx)

	var (
		grantEmail  string
		grantDigest []byte
		grantStatus string
		grantExpiry time.Time
	)

	err = tx.QueryRow(
		ctx,
		`
SELECT
	email,
	grant_digest,
	status,
	expires_at
FROM public.auth_registration_grants
WHERE id = $1::uuid
FOR UPDATE
`,
		command.Grant.GrantID,
	).Scan(
		&grantEmail,
		&grantDigest,
		&grantStatus,
		&grantExpiry,
	)

	if errors.Is(err, pgx.ErrNoRows) {
		return identity.User{}, domainregistration.ErrGrantNotFound
	}
	if err != nil {
		return identity.User{}, mapRegistrationAccountPostgresError(
			fmt.Errorf("lock Registration Grant for account creation: %w", err),
		)
	}

	if grantEmail != command.Grant.Email {
		return identity.User{}, domainregistration.ErrGrantNotFound
	}

	switch domainregistration.GrantStatus(grantStatus) {
	case domainregistration.GrantStatusActive:
		// Continue.

	case domainregistration.GrantStatusConsumed:
		return identity.User{}, domainregistration.ErrGrantConsumed

	case domainregistration.GrantStatusExpired:
		return identity.User{}, domainregistration.ErrGrantExpired

	case domainregistration.GrantStatusRevoked:
		return identity.User{}, domainregistration.ErrGrantRevoked

	default:
		return identity.User{}, domainregistration.ErrGrantConflict
	}

	if !hmac.Equal(grantDigest, command.Grant.Digest) {
		return identity.User{}, domainregistration.ErrGrantNotFound
	}

	if !grantExpiry.Equal(command.Grant.ExpiresAt) {
		return identity.User{}, domainregistration.ErrGrantConflict
	}

	var unexpired bool
	err = tx.QueryRow(
		ctx,
		`
SELECT expires_at > clock_timestamp()
FROM public.auth_registration_grants
WHERE id = $1::uuid
`,
		command.Grant.GrantID,
	).Scan(&unexpired)
	if err != nil {
		return identity.User{}, fmt.Errorf(
			"check Registration Grant expiry: %w",
			err,
		)
	}
	if !unexpired {
		return identity.User{}, domainregistration.ErrGrantExpired
	}

	var user identity.User
	var status string

	err = tx.QueryRow(
		ctx,
		`
INSERT INTO public.users (
	id,
	username,
	password_hash,
	status,
	email,
	email_verified_at
)
VALUES (
	gen_random_uuid(),
	$1,
	$2,
	'ACTIVE',
	$3,
	$4
)
RETURNING
	id::text,
	username,
	status
`,
		command.Username,
		command.PasswordHash,
		command.Email,
		command.EmailVerifiedAt,
	).Scan(
		&user.ID,
		&user.Username,
		&status,
	)
	if err != nil {
		return identity.User{}, mapRegistrationAccountPostgresError(
			fmt.Errorf("insert registered user: %w", err),
		)
	}

	user.Status = identity.AccountStatus(status)

	// Migration 000012 consumes the Registration Grant through its
	// AFTER INSERT trigger. This query verifies the trigger's result.
	// The repository deliberately does not update the grant itself.
	var (
		consumedStatus string
		consumedUserID string
	)

	err = tx.QueryRow(
		ctx,
		`
SELECT
	status,
	COALESCE(consumed_user_id::text, '')
FROM public.auth_registration_grants
WHERE id = $1::uuid
`,
		command.Grant.GrantID,
	).Scan(
		&consumedStatus,
		&consumedUserID,
	)
	if err != nil {
		return identity.User{}, mapRegistrationAccountPostgresError(
			fmt.Errorf("verify Registration Grant consumption: %w", err),
		)
	}

	if consumedStatus != string(domainregistration.GrantStatusConsumed) ||
		consumedUserID != user.ID {
		return identity.User{}, domainregistration.ErrGrantConflict
	}

	if err := tx.Commit(ctx); err != nil {
		return identity.User{}, fmt.Errorf(
			"commit registered account creation: %w",
			err,
		)
	}

	// Never return password hashes from the persistence adapter.
	user.PasswordHash = ""

	return user, nil
}

func (r *RegistrationRepository) validate() error {
	if r == nil || r.pool == nil {
		return errors.New("registration repository database pool is nil")
	}
	return nil
}

func validateRegisteredAccountCommand(
	command appauth.CreateRegisteredAccountCommand,
) error {
	if command.Username == "" ||
		identity.NormalizeUsername(command.Username) != command.Username ||
		command.Email == "" ||
		identity.NormalizeEmail(command.Email) != command.Email ||
		identity.ValidateEmailSyntax(command.Email) != nil ||
		command.PasswordHash == "" ||
		command.EmailVerifiedAt.IsZero() ||
		command.Grant.GrantID == "" ||
		command.Grant.Email != command.Email ||
		len(command.Grant.Digest) != 32 ||
		command.Grant.ExpiresAt.IsZero() {
		return domainregistration.ErrInvalidRegistrationRequest
	}

	return nil
}

func mapRegistrationAccountPostgresError(err error) error {
	if err == nil {
		return nil
	}

	var pgErr *pgconn.PgError
	if !errors.As(err, &pgErr) {
		return err
	}

	switch pgErr.Code {
	case "23505":
		switch pgErr.ConstraintName {
		case "users_username_active_uq":
			return domainregistration.ErrUsernameAlreadyTaken

		case "users_email_active_uq":
			return domainregistration.ErrEmailAlreadyRegistered

		case "auth_registration_grants_consumed_user_uq":
			return domainregistration.ErrGrantConsumed

		default:
			return domainregistration.ErrRegistrationUnavailable
		}

	case "23514":
		switch pgErr.ConstraintName {
		case "users_registration_grant_required_chk":
			return domainregistration.ErrGrantExpired

		case "users_registration_grant_consume_chk":
			return domainregistration.ErrGrantConflict

		case "users_username_lowercase_chk",
			"users_username_not_empty_chk":
			return domainregistration.ErrInvalidUsername

		case "users_email_lowercase_chk",
			"users_email_integrity_chk",
			"users_email_verification_pair_chk":
			return domainregistration.ErrInvalidRegistrationRequest

		default:
			return domainregistration.ErrRegistrationUnavailable
		}

	case "23503":
		return domainregistration.ErrGrantNotFound

	case "22P02":
		return domainregistration.ErrInvalidRegistrationRequest
	}

	return fmt.Errorf("registration persistence error: %w", err)
}
