package postgres

import (
	"context"
	"crypto/hmac"
	"errors"
	"fmt"
	"time"

	appauth "FB/internal/application/auth"
	domainregistration "FB/internal/domain/registration"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
	"github.com/jackc/pgx/v5/pgtype"
	"github.com/jackc/pgx/v5/pgxpool"
)

type RegistrationGrantRepository struct {
	pool *pgxpool.Pool
}

var _ appauth.RegistrationGrantRepository = (*RegistrationGrantRepository)(nil)

func NewRegistrationGrantRepository(
	pool *pgxpool.Pool,
) *RegistrationGrantRepository {
	return &RegistrationGrantRepository{
		pool: pool,
	}
}

const registrationGrantSelect = `
SELECT
	id::text,
	challenge_id::text,
	email,
	grant_digest,
	status,
	issued_at,
	expires_at,
	consumed_at,
	COALESCE(consumed_user_id::text, ''),
	expired_at,
	revoked_at,
	updated_at
FROM public.auth_registration_grants
`

func (r *RegistrationGrantRepository) CreateFromVerifiedChallenge(
	ctx context.Context,
	command appauth.CreateRegistrationGrantCommand,
) (domainregistration.Grant, error) {
	if err := r.validate(); err != nil {
		return domainregistration.Grant{}, err
	}

	if command.ID == "" ||
		command.ChallengeID == "" ||
		len(command.Digest) != 32 ||
		command.IssuedAt.IsZero() ||
		command.ExpiresAt.IsZero() ||
		!command.ExpiresAt.After(command.IssuedAt) {
		return domainregistration.Grant{}, domainregistration.ErrInvalidGrantRequest
	}

	tx, err := r.pool.BeginTx(ctx, pgx.TxOptions{})
	if err != nil {
		return domainregistration.Grant{}, fmt.Errorf(
			"begin registration grant creation: %w",
			err,
		)
	}
	defer rollbackOTPTransaction(ctx, tx)

	// Lock the source OTP challenge.
	// This prevents concurrent requests from issuing separate grants
	// against the same verified challenge.
	var (
		purpose         string
		email           string
		userID          string
		challengeStatus string
		verifiedAt      pgtype.Timestamptz
		challengeExpiry pgtype.Timestamptz
		consumedAt      pgtype.Timestamptz
	)

	err = tx.QueryRow(
		ctx,
		`
SELECT
	purpose,
	email,
	COALESCE(user_id::text, ''),
	status,
	verified_at,
	expires_at,
	consumed_at
FROM public.auth_email_otp_challenges
WHERE id = $1::uuid
FOR UPDATE
`,
		command.ChallengeID,
	).Scan(
		&purpose,
		&email,
		&userID,
		&challengeStatus,
		&verifiedAt,
		&challengeExpiry,
		&consumedAt,
	)

	if errors.Is(err, pgx.ErrNoRows) {
		return domainregistration.Grant{}, domainregistration.ErrGrantSourceNotVerified
	}
	if err != nil {
		return domainregistration.Grant{}, mapRegistrationGrantPostgresError(
			fmt.Errorf("lock registration OTP challenge: %w", err),
		)
	}

	// Registration challenges must not be bound to an existing user.
	if purpose != "REGISTRATION" || userID != "" {
		return domainregistration.Grant{}, domainregistration.ErrGrantSourceNotVerified
	}

	// Idempotent recovery:
	// If the challenge was already consumed, return its original grant
	// only when it is still ACTIVE and the digest matches.
	if challengeStatus == "CONSUMED" {
		grant, lookupErr := scanRegistrationGrant(tx.QueryRow(
			ctx,
			registrationGrantSelect+`
WHERE challenge_id = $1::uuid
FOR UPDATE
`,
			command.ChallengeID,
		))

		if errors.Is(lookupErr, pgx.ErrNoRows) {
			return domainregistration.Grant{}, domainregistration.ErrGrantConsumed
		}
		if lookupErr != nil {
			return domainregistration.Grant{}, mapRegistrationGrantPostgresError(
				fmt.Errorf("load existing registration grant: %w", lookupErr),
			)
		}

		if grant.Status != domainregistration.GrantStatusActive {
			return domainregistration.Grant{}, registrationGrantTerminalError(
				grant.Status,
			)
		}

		if !hmac.Equal(grant.Digest, command.Digest) {
			return domainregistration.Grant{}, domainregistration.ErrGrantConflict
		}

		if err := tx.Commit(ctx); err != nil {
			return domainregistration.Grant{}, fmt.Errorf(
				"commit idempotent registration grant lookup: %w",
				err,
			)
		}

		return grant, nil
	}

	if challengeStatus != "VERIFIED" ||
		!verifiedAt.Valid ||
		!challengeExpiry.Valid ||
		consumedAt.Valid ||
		verifiedAt.Time.After(challengeExpiry.Time) {
		return domainregistration.Grant{}, domainregistration.ErrGrantSourceNotVerified
	}

	// The database clock is authoritative for grant issuance and expiry.
	var dbNow time.Time

	err = tx.QueryRow(
		ctx,
		`SELECT clock_timestamp()`,
	).Scan(&dbNow)
	if err != nil {
		return domainregistration.Grant{}, fmt.Errorf(
			"read database clock for registration grant: %w",
			err,
		)
	}

	issuedAt := command.IssuedAt.UTC()
	expiresAt := command.ExpiresAt.UTC()

	// issued_at must not precede successful OTP verification.
	if issuedAt.Before(verifiedAt.Time) {
		issuedAt = verifiedAt.Time
	}

	// The migration rejects future issued_at values.
	if issuedAt.After(dbNow) {
		issuedAt = dbNow
	}

	if verifiedAt.Time.After(dbNow) ||
		issuedAt.Before(verifiedAt.Time) {
		return domainregistration.Grant{}, domainregistration.ErrGrantSourceNotVerified
	}

	if !expiresAt.After(dbNow) || !expiresAt.After(issuedAt) {
		return domainregistration.Grant{}, domainregistration.ErrInvalidGrantRequest
	}

	// Lock an existing ACTIVE grant for the same email.
	// The partial unique index guarantees at most one matching row.
	var existingGrantID string

	err = tx.QueryRow(
		ctx,
		`
SELECT id::text
FROM public.auth_registration_grants
WHERE email = $1
  AND status = 'ACTIVE'
FOR UPDATE
`,
		email,
	).Scan(&existingGrantID)

	switch {
	case err == nil:
		// An expired ACTIVE grant must become EXPIRED before a new
		// grant can be inserted for the same email.
		tag, updateErr := tx.Exec(
			ctx,
			`
WITH db_clock AS MATERIALIZED (
	SELECT clock_timestamp() AS now
)
UPDATE public.auth_registration_grants AS g
SET
	status = 'EXPIRED',
	grant_digest = NULL,
	expired_at = GREATEST(g.expires_at, db_clock.now),
	updated_at = db_clock.now
FROM db_clock
WHERE g.id = $1::uuid
  AND g.status = 'ACTIVE'
  AND g.expires_at <= db_clock.now
`,
			existingGrantID,
		)
		if updateErr != nil {
			return domainregistration.Grant{}, mapRegistrationGrantPostgresError(
				fmt.Errorf("expire previous registration grant: %w", updateErr),
			)
		}

		if tag.RowsAffected() != 1 {
			// The existing grant remains ACTIVE and has not expired.
			return domainregistration.Grant{}, domainregistration.ErrGrantAlreadyActive
		}

	case errors.Is(err, pgx.ErrNoRows):
		// No previous ACTIVE grant exists.

	default:
		return domainregistration.Grant{}, mapRegistrationGrantPostgresError(
			fmt.Errorf("lock existing registration grant: %w", err),
		)
	}

	// Consume the verified OTP challenge.
	// Migration 000012 requires the persisted source challenge
	// to be CONSUMED before a grant can be inserted.
	tag, err := tx.Exec(
		ctx,
		`
UPDATE public.auth_email_otp_challenges
SET
	status = 'CONSUMED',
	consumed_at = clock_timestamp(),
	updated_at = clock_timestamp()
WHERE id = $1::uuid
  AND purpose = 'REGISTRATION'
  AND user_id IS NULL
  AND status = 'VERIFIED'
  AND verified_at IS NOT NULL
  AND expires_at IS NOT NULL
  AND verified_at <= expires_at
  AND verified_at <= clock_timestamp()
`,
		command.ChallengeID,
	)
	if err != nil {
		return domainregistration.Grant{}, mapRegistrationGrantPostgresError(
			fmt.Errorf("consume verified registration challenge: %w", err),
		)
	}
	if tag.RowsAffected() != 1 {
		return domainregistration.Grant{}, domainregistration.ErrGrantSourceNotVerified
	}

	// Insert the ACTIVE grant.
	// The database source trigger independently validates the consumed
	// challenge, canonical email, and email availability.
	grant, err := scanRegistrationGrant(tx.QueryRow(
		ctx,
		`
INSERT INTO public.auth_registration_grants (
	id,
	challenge_id,
	email,
	grant_digest,
	status,
	issued_at,
	expires_at,
	updated_at
)
VALUES (
	$1::uuid,
	$2::uuid,
	$3,
	$4,
	'ACTIVE',
	$5,
	$6,
	clock_timestamp()
)
RETURNING
	id::text,
	challenge_id::text,
	email,
	grant_digest,
	status,
	issued_at,
	expires_at,
	consumed_at,
	COALESCE(consumed_user_id::text, ''),
	expired_at,
	revoked_at,
	updated_at
`,
		command.ID,
		command.ChallengeID,
		email,
		command.Digest,
		issuedAt,
		expiresAt,
	))
	if err != nil {
		return domainregistration.Grant{}, mapRegistrationGrantPostgresError(
			fmt.Errorf("insert registration grant: %w", err),
		)
	}

	if err := tx.Commit(ctx); err != nil {
		return domainregistration.Grant{}, fmt.Errorf(
			"commit registration grant creation: %w",
			err,
		)
	}

	return grant, nil
}

func (r *RegistrationGrantRepository) FindByDigest(
	ctx context.Context,
	digest []byte,
) (domainregistration.Grant, error) {
	if err := r.validate(); err != nil {
		return domainregistration.Grant{}, err
	}

	if len(digest) != 32 {
		return domainregistration.Grant{}, domainregistration.ErrGrantNotFound
	}

	// Do not filter by expiry here.
	// The application service must be able to distinguish an ACTIVE
	// but expired grant and request its explicit EXPIRED transition.
	// Terminal grants have a NULL digest.
	grant, err := scanRegistrationGrant(r.pool.QueryRow(
		ctx,
		registrationGrantSelect+`
WHERE grant_digest = $1
`,
		digest,
	))

	if errors.Is(err, pgx.ErrNoRows) {
		return domainregistration.Grant{}, domainregistration.ErrGrantNotFound
	}
	if err != nil {
		return domainregistration.Grant{}, mapRegistrationGrantPostgresError(
			fmt.Errorf("find registration grant by digest: %w", err),
		)
	}

	return grant, nil
}

func (r *RegistrationGrantRepository) Expire(
	ctx context.Context,
	grantID string,
	now time.Time,
) error {
	if err := r.validate(); err != nil {
		return err
	}

	if grantID == "" || now.IsZero() {
		return domainregistration.ErrInvalidGrantRequest
	}

	tx, err := r.pool.BeginTx(ctx, pgx.TxOptions{})
	if err != nil {
		return fmt.Errorf("begin registration grant expiration: %w", err)
	}
	defer rollbackOTPTransaction(ctx, tx)

	var (
		status    string
		isExpired bool
	)

	err = tx.QueryRow(
		ctx,
		`
SELECT
	status,
	expires_at <= clock_timestamp()
FROM public.auth_registration_grants
WHERE id = $1::uuid
FOR UPDATE
`,
		grantID,
	).Scan(
		&status,
		&isExpired,
	)

	if errors.Is(err, pgx.ErrNoRows) {
		return domainregistration.ErrGrantNotFound
	}
	if err != nil {
		return mapRegistrationGrantPostgresError(
			fmt.Errorf("lock registration grant for expiration: %w", err),
		)
	}

	if status != string(domainregistration.GrantStatusActive) {
		return registrationGrantTerminalError(
			domainregistration.GrantStatus(status),
		)
	}

	if !isExpired {
		return domainregistration.ErrGrantConflict
	}

	// Use one database-clock snapshot for status and terminal timestamp.
	tag, err := tx.Exec(
		ctx,
		`
WITH db_clock AS MATERIALIZED (
	SELECT clock_timestamp() AS now
)
UPDATE public.auth_registration_grants AS g
SET
	status = 'EXPIRED',
	grant_digest = NULL,
	expired_at = GREATEST(g.expires_at, db_clock.now),
	updated_at = db_clock.now
FROM db_clock
WHERE g.id = $1::uuid
  AND g.status = 'ACTIVE'
  AND g.expires_at <= db_clock.now
`,
		grantID,
	)
	if err != nil {
		return mapRegistrationGrantPostgresError(
			fmt.Errorf("expire registration grant: %w", err),
		)
	}

	if tag.RowsAffected() != 1 {
		return domainregistration.ErrGrantConflict
	}

	if err := tx.Commit(ctx); err != nil {
		return fmt.Errorf(
			"commit registration grant expiration: %w",
			err,
		)
	}

	return nil
}

func (r *RegistrationGrantRepository) Revoke(
	ctx context.Context,
	grantID string,
	now time.Time,
) error {
	if err := r.validate(); err != nil {
		return err
	}

	if grantID == "" || now.IsZero() {
		return domainregistration.ErrInvalidGrantRequest
	}

	tx, err := r.pool.BeginTx(ctx, pgx.TxOptions{})
	if err != nil {
		return fmt.Errorf("begin registration grant revocation: %w", err)
	}
	defer rollbackOTPTransaction(ctx, tx)

	var status string

	err = tx.QueryRow(
		ctx,
		`
SELECT status
FROM public.auth_registration_grants
WHERE id = $1::uuid
FOR UPDATE
`,
		grantID,
	).Scan(&status)

	if errors.Is(err, pgx.ErrNoRows) {
		return domainregistration.ErrGrantNotFound
	}
	if err != nil {
		return mapRegistrationGrantPostgresError(
			fmt.Errorf("lock registration grant for revocation: %w", err),
		)
	}

	if status != string(domainregistration.GrantStatusActive) {
		return registrationGrantTerminalError(
			domainregistration.GrantStatus(status),
		)
	}

	// Resolve expiration and revocation atomically.
	// A grant that has expired by database time must not be marked REVOKED.
	var finalStatus string

	err = tx.QueryRow(
		ctx,
		`
WITH db_clock AS MATERIALIZED (
	SELECT clock_timestamp() AS now
)
UPDATE public.auth_registration_grants AS g
SET
	status = CASE
		WHEN g.expires_at <= db_clock.now THEN 'EXPIRED'
		ELSE 'REVOKED'
	END,
	grant_digest = NULL,
	expired_at = CASE
		WHEN g.expires_at <= db_clock.now
		THEN GREATEST(g.expires_at, db_clock.now)
		ELSE NULL
	END,
	revoked_at = CASE
		WHEN g.expires_at > db_clock.now
		THEN GREATEST(g.issued_at, db_clock.now)
		ELSE NULL
	END,
	updated_at = db_clock.now
FROM db_clock
WHERE g.id = $1::uuid
  AND g.status = 'ACTIVE'
RETURNING g.status
`,
		grantID,
	).Scan(&finalStatus)

	if errors.Is(err, pgx.ErrNoRows) {
		return domainregistration.ErrGrantConflict
	}
	if err != nil {
		return mapRegistrationGrantPostgresError(
			fmt.Errorf("revoke registration grant: %w", err),
		)
	}

	if err := tx.Commit(ctx); err != nil {
		return fmt.Errorf(
			"commit registration grant revocation: %w",
			err,
		)
	}

	if finalStatus == string(domainregistration.GrantStatusExpired) {
		return domainregistration.ErrGrantExpired
	}

	if finalStatus != string(domainregistration.GrantStatusRevoked) {
		return domainregistration.ErrGrantConflict
	}

	return nil
}

func (r *RegistrationGrantRepository) validate() error {
	if r == nil || r.pool == nil {
		return errors.New("registration grant repository database pool is nil")
	}

	return nil
}

func scanRegistrationGrant(
	row pgx.Row,
) (domainregistration.Grant, error) {
	var (
		grant      domainregistration.Grant
		status     string
		consumedAt pgtype.Timestamptz
		expiredAt  pgtype.Timestamptz
		revokedAt  pgtype.Timestamptz
	)

	err := row.Scan(
		&grant.ID,
		&grant.ChallengeID,
		&grant.Email,
		&grant.Digest,
		&status,
		&grant.IssuedAt,
		&grant.ExpiresAt,
		&consumedAt,
		&grant.ConsumedUserID,
		&expiredAt,
		&revokedAt,
		&grant.UpdatedAt,
	)
	if err != nil {
		return domainregistration.Grant{}, err
	}

	grant.Status = domainregistration.GrantStatus(status)

	if consumedAt.Valid {
		value := consumedAt.Time
		grant.ConsumedAt = &value
	}

	if expiredAt.Valid {
		value := expiredAt.Time
		grant.ExpiredAt = &value
	}

	if revokedAt.Valid {
		value := revokedAt.Time
		grant.RevokedAt = &value
	}

	return grant, nil
}

func registrationGrantTerminalError(
	status domainregistration.GrantStatus,
) error {
	switch status {
	case domainregistration.GrantStatusConsumed:
		return domainregistration.ErrGrantConsumed

	case domainregistration.GrantStatusExpired:
		return domainregistration.ErrGrantExpired

	case domainregistration.GrantStatusRevoked:
		return domainregistration.ErrGrantRevoked

	default:
		return domainregistration.ErrGrantConflict
	}
}

func mapRegistrationGrantPostgresError(err error) error {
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
		case "auth_registration_grants_challenge_uq":
			return domainregistration.ErrGrantConsumed

		case "auth_registration_grants_active_email_uq":
			return domainregistration.ErrGrantAlreadyActive

		case "auth_registration_grants_digest_uq":
			return domainregistration.ErrGrantConflict

		case "auth_registration_grants_consumed_user_uq":
			return domainregistration.ErrGrantConflict

		default:
			return domainregistration.ErrGrantConflict
		}

	case "23503":
		switch pgErr.ConstraintName {
		case "auth_registration_grants_challenge_fk":
			return domainregistration.ErrGrantSourceNotVerified

		case "auth_registration_grants_consumed_user_fk":
			return domainregistration.ErrGrantConflict

		default:
			return domainregistration.ErrGrantConflict
		}

	case "23514":
		switch pgErr.ConstraintName {
		case "auth_registration_grant_source_chk":
			return domainregistration.ErrGrantSourceNotVerified

		case "auth_registration_grant_expiry_chk",
			"auth_registration_grant_expired_chk":
			return domainregistration.ErrGrantExpired

		case "auth_registration_grant_email_available_chk":
			return domainregistration.ErrGrantConflict

		case "auth_registration_grants_email_chk",
			"auth_registration_grants_digest_chk",
			"auth_registration_grants_status_chk",
			"auth_registration_grants_expiry_chk",
			"auth_registration_grants_state_chk":
			return domainregistration.ErrInvalidGrantRequest

		default:
			return domainregistration.ErrGrantConflict
		}

	case "22P02":
		return domainregistration.ErrInvalidGrantRequest
	}

	return fmt.Errorf(
		"registration grant persistence error: %w",
		err,
	)
}
