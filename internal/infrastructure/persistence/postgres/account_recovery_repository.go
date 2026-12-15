package postgres

import (
	"context"
	"crypto/hmac"
	"errors"
	"fmt"
	"time"

	appauth "FB/internal/application/auth"
	domainrecovery "FB/internal/domain/accountrecovery"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
	"github.com/jackc/pgx/v5/pgtype"
	"github.com/jackc/pgx/v5/pgxpool"
)

type AccountRecoveryGrantRepository struct {
	pool *pgxpool.Pool
}

var _ appauth.AccountRecoveryGrantRepository = (*AccountRecoveryGrantRepository)(nil)

func NewAccountRecoveryGrantRepository(
	pool *pgxpool.Pool,
) *AccountRecoveryGrantRepository {
	return &AccountRecoveryGrantRepository{pool: pool}
}

const accountRecoveryGrantSelect = `
SELECT
	id::text,
	challenge_id::text,
	user_id::text,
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
FROM public.auth_account_recovery_grants
`

func (r *AccountRecoveryGrantRepository) CreateFromVerifiedChallenge(
	ctx context.Context,
	command appauth.CreateAccountRecoveryGrantCommand,
) (domainrecovery.Grant, error) {
	if err := r.validate(); err != nil {
		return domainrecovery.Grant{}, err
	}

	if command.ID == "" ||
		command.ChallengeID == "" ||
		len(command.Digest) != 32 ||
		command.IssuedAt.IsZero() ||
		command.ExpiresAt.IsZero() ||
		!command.ExpiresAt.After(command.IssuedAt) {
		return domainrecovery.Grant{}, domainrecovery.ErrInvalidGrantRequest
	}

	tx, err := r.pool.BeginTx(ctx, pgx.TxOptions{})
	if err != nil {
		return domainrecovery.Grant{}, fmt.Errorf(
			"begin account recovery grant creation: %w",
			err,
		)
	}
	defer rollbackOTPTransaction(ctx, tx)

	// Lock the source challenge so concurrent grant issuance cannot
	// consume the same challenge independently.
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
		return domainrecovery.Grant{}, domainrecovery.ErrGrantSourceNotVerified
	}
	if err != nil {
		return domainrecovery.Grant{}, mapAccountRecoveryGrantPostgresError(
			fmt.Errorf("lock account recovery OTP challenge: %w", err),
		)
	}

	if purpose != "ACCOUNT_RECOVERY" || userID == "" {
		return domainrecovery.Grant{}, domainrecovery.ErrGrantSourceNotVerified
	}

	// Idempotency:
	// A consumed challenge may only return its original ACTIVE grant.
	// It must never create a replacement grant or reopen a terminal one.
	if challengeStatus == "CONSUMED" {
		grant, lookupErr := scanAccountRecoveryGrant(tx.QueryRow(
			ctx,
			accountRecoveryGrantSelect+`
WHERE challenge_id = $1::uuid
FOR UPDATE
`,
			command.ChallengeID,
		))

		if errors.Is(lookupErr, pgx.ErrNoRows) {
			return domainrecovery.Grant{}, domainrecovery.ErrGrantConsumed
		}
		if lookupErr != nil {
			return domainrecovery.Grant{}, mapAccountRecoveryGrantPostgresError(
				fmt.Errorf("load existing account recovery grant: %w", lookupErr),
			)
		}

		if grant.Status != domainrecovery.GrantStatusActive {
			return domainrecovery.Grant{}, accountRecoveryGrantTerminalError(
				grant.Status,
			)
		}

		if !hmac.Equal(grant.Digest, command.Digest) {
			return domainrecovery.Grant{}, domainrecovery.ErrGrantConflict
		}

		if err := tx.Commit(ctx); err != nil {
			return domainrecovery.Grant{}, fmt.Errorf(
				"commit idempotent account recovery grant lookup: %w",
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
		return domainrecovery.Grant{}, domainrecovery.ErrGrantSourceNotVerified
	}

	// Lock and validate the account identity.
	// email is nullable in the users schema, so scan it as pgtype.Text.
	var (
		accountEmail         pgtype.Text
		accountEmailVerified pgtype.Timestamptz
		accountStatus        string
		accountDeletedAt     pgtype.Timestamptz
	)

	err = tx.QueryRow(
		ctx,
		`
SELECT
	email,
	email_verified_at,
	status,
	deleted_at
FROM public.users
WHERE id = $1::uuid
FOR SHARE
`,
		userID,
	).Scan(
		&accountEmail,
		&accountEmailVerified,
		&accountStatus,
		&accountDeletedAt,
	)

	if errors.Is(err, pgx.ErrNoRows) {
		return domainrecovery.Grant{}, domainrecovery.ErrRecoveryAccountNotFound
	}
	if err != nil {
		return domainrecovery.Grant{}, fmt.Errorf(
			"lock recovery account identity: %w",
			err,
		)
	}

	if !accountEmail.Valid ||
		accountEmail.String == "" ||
		accountEmail.String != email ||
		!accountEmailVerified.Valid ||
		accountStatus != "ACTIVE" ||
		accountDeletedAt.Valid {
		return domainrecovery.Grant{}, domainrecovery.ErrRecoveryAccountNotFound
	}

	// PostgreSQL's clock is authoritative for grant lifetime checks.
	// Clamp a future application timestamp to database time.
	var dbNow time.Time

	err = tx.QueryRow(
		ctx,
		`SELECT clock_timestamp()`,
	).Scan(&dbNow)
	if err != nil {
		return domainrecovery.Grant{}, fmt.Errorf(
			"read database clock for account recovery grant: %w",
			err,
		)
	}

	issuedAt := command.IssuedAt.UTC()
	expiresAt := command.ExpiresAt.UTC()

	if issuedAt.After(dbNow) {
		issuedAt = dbNow
	}

	if issuedAt.Before(verifiedAt.Time) {
		return domainrecovery.Grant{}, domainrecovery.ErrGrantSourceNotVerified
	}

	if !expiresAt.After(dbNow) || !expiresAt.After(issuedAt) {
		return domainrecovery.Grant{}, domainrecovery.ErrInvalidGrantRequest
	}

	// Consume the verified OTP challenge.
	// The source challenge trigger requires CONSUMED before grant insertion.
	tag, err := tx.Exec(
		ctx,
		`
UPDATE public.auth_email_otp_challenges
SET
	status = 'CONSUMED',
	consumed_at = $2,
	updated_at = clock_timestamp()
WHERE id = $1::uuid
  AND status = 'VERIFIED'
  AND purpose = 'ACCOUNT_RECOVERY'
  AND user_id = $3::uuid
  AND verified_at IS NOT NULL
  AND expires_at IS NOT NULL
  AND verified_at <= expires_at
  AND verified_at <= $2
`,
		command.ChallengeID,
		issuedAt,
		userID,
	)
	if err != nil {
		return domainrecovery.Grant{}, mapAccountRecoveryGrantPostgresError(
			fmt.Errorf("consume verified account recovery challenge: %w", err),
		)
	}
	if tag.RowsAffected() != 1 {
		return domainrecovery.Grant{}, domainrecovery.ErrGrantSourceNotVerified
	}

	// Retire any previous ACTIVE grant for this account.
	//
	// Expired ACTIVE grants must become EXPIRED, not REVOKED.
	// One materialized database-clock value keeps the status and
	// terminal timestamp consistent with the migration state trigger.
	_, err = tx.Exec(
		ctx,
		`
WITH db_clock AS MATERIALIZED (
	SELECT clock_timestamp() AS now
)
UPDATE public.auth_account_recovery_grants AS g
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
WHERE g.user_id = $1::uuid
  AND g.status = 'ACTIVE'
`,
		userID,
	)
	if err != nil {
		return domainrecovery.Grant{}, mapAccountRecoveryGrantPostgresError(
			fmt.Errorf("retire previous account recovery grants: %w", err),
		)
	}

	// Insert the replacement grant.
	// The migration's source guard validates the consumed challenge
	// and the current verified account identity.
	grant, err := scanAccountRecoveryGrant(tx.QueryRow(
		ctx,
		`
INSERT INTO public.auth_account_recovery_grants (
	id,
	challenge_id,
	user_id,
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
	$3::uuid,
	$4,
	$5,
	'ACTIVE',
	$6,
	$7,
	clock_timestamp()
)
RETURNING
	id::text,
	challenge_id::text,
	user_id::text,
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
		userID,
		email,
		command.Digest,
		issuedAt,
		expiresAt,
	))
	if err != nil {
		return domainrecovery.Grant{}, mapAccountRecoveryGrantPostgresError(
			fmt.Errorf("insert account recovery grant: %w", err),
		)
	}

	if err := tx.Commit(ctx); err != nil {
		return domainrecovery.Grant{}, fmt.Errorf(
			"commit account recovery grant creation: %w",
			err,
		)
	}

	return grant, nil
}

func (r *AccountRecoveryGrantRepository) FindByDigest(
	ctx context.Context,
	digest []byte,
) (domainrecovery.Grant, error) {
	if err := r.validate(); err != nil {
		return domainrecovery.Grant{}, err
	}

	if len(digest) != 32 {
		return domainrecovery.Grant{}, domainrecovery.ErrGrantNotFound
	}

	grant, err := scanAccountRecoveryGrant(r.pool.QueryRow(
		ctx,
		accountRecoveryGrantSelect+`
WHERE grant_digest = $1
  AND status = 'ACTIVE'
`,
		digest,
	))
	if errors.Is(err, pgx.ErrNoRows) {
		return domainrecovery.Grant{}, domainrecovery.ErrGrantNotFound
	}
	if err != nil {
		return domainrecovery.Grant{}, mapAccountRecoveryGrantPostgresError(
			fmt.Errorf("find account recovery grant by digest: %w", err),
		)
	}

	return grant, nil
}

func (r *AccountRecoveryGrantRepository) Expire(
	ctx context.Context,
	grantID string,
	now time.Time,
) error {
	if err := r.validate(); err != nil {
		return err
	}

	if grantID == "" || now.IsZero() {
		return domainrecovery.ErrInvalidGrantRequest
	}

	tx, err := r.pool.BeginTx(ctx, pgx.TxOptions{})
	if err != nil {
		return fmt.Errorf("begin account recovery grant expiration: %w", err)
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
FROM public.auth_account_recovery_grants
WHERE id = $1::uuid
FOR UPDATE
`,
		grantID,
	).Scan(
		&status,
		&isExpired,
	)

	if errors.Is(err, pgx.ErrNoRows) {
		return domainrecovery.ErrGrantNotFound
	}
	if err != nil {
		return mapAccountRecoveryGrantPostgresError(
			fmt.Errorf("lock account recovery grant for expiration: %w", err),
		)
	}

	if status != string(domainrecovery.GrantStatusActive) {
		return accountRecoveryGrantTerminalError(
			domainrecovery.GrantStatus(status),
		)
	}

	if !isExpired {
		return domainrecovery.ErrGrantConflict
	}

	// Expiration is evaluated against PostgreSQL's clock because
	// the database state trigger enforces the same clock boundary.
	tag, err := tx.Exec(
		ctx,
		`
WITH db_clock AS MATERIALIZED (
	SELECT clock_timestamp() AS now
)
UPDATE public.auth_account_recovery_grants AS g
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
		return mapAccountRecoveryGrantPostgresError(
			fmt.Errorf("expire account recovery grant: %w", err),
		)
	}

	if tag.RowsAffected() != 1 {
		return domainrecovery.ErrGrantConflict
	}

	if err := tx.Commit(ctx); err != nil {
		return fmt.Errorf(
			"commit account recovery grant expiration: %w",
			err,
		)
	}

	return nil
}

func (r *AccountRecoveryGrantRepository) Revoke(
	ctx context.Context,
	grantID string,
	now time.Time,
) error {
	if err := r.validate(); err != nil {
		return err
	}

	if grantID == "" || now.IsZero() {
		return domainrecovery.ErrInvalidGrantRequest
	}

	tx, err := r.pool.BeginTx(ctx, pgx.TxOptions{})
	if err != nil {
		return fmt.Errorf("begin account recovery grant revocation: %w", err)
	}
	defer rollbackOTPTransaction(ctx, tx)

	var status string

	err = tx.QueryRow(
		ctx,
		`
SELECT status
FROM public.auth_account_recovery_grants
WHERE id = $1::uuid
FOR UPDATE
`,
		grantID,
	).Scan(&status)

	if errors.Is(err, pgx.ErrNoRows) {
		return domainrecovery.ErrGrantNotFound
	}
	if err != nil {
		return mapAccountRecoveryGrantPostgresError(
			fmt.Errorf("lock account recovery grant for revocation: %w", err),
		)
	}

	if status != string(domainrecovery.GrantStatusActive) {
		return accountRecoveryGrantTerminalError(
			domainrecovery.GrantStatus(status),
		)
	}

	// Decide between EXPIRED and REVOKED in one statement.
	// This avoids a race where the grant expires between a preliminary
	// expiry check and the actual revocation update.
	var finalStatus string

	err = tx.QueryRow(
		ctx,
		`
WITH db_clock AS MATERIALIZED (
	SELECT clock_timestamp() AS now
)
UPDATE public.auth_account_recovery_grants AS g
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
		return domainrecovery.ErrGrantConflict
	}
	if err != nil {
		return mapAccountRecoveryGrantPostgresError(
			fmt.Errorf("revoke account recovery grant: %w", err),
		)
	}

	if finalStatus != string(domainrecovery.GrantStatusExpired) &&
		finalStatus != string(domainrecovery.GrantStatusRevoked) {
		return domainrecovery.ErrGrantConflict
	}

	if err := tx.Commit(ctx); err != nil {
		return fmt.Errorf(
			"commit account recovery grant revocation: %w",
			err,
		)
	}

	if finalStatus == string(domainrecovery.GrantStatusExpired) {
		return domainrecovery.ErrGrantExpired
	}

	return nil
}

func (r *AccountRecoveryGrantRepository) validate() error {
	if r == nil || r.pool == nil {
		return errors.New("account recovery grant repository database pool is nil")
	}

	return nil
}

func scanAccountRecoveryGrant(
	row pgx.Row,
) (domainrecovery.Grant, error) {
	var (
		grant      domainrecovery.Grant
		status     string
		consumedAt pgtype.Timestamptz
		expiredAt  pgtype.Timestamptz
		revokedAt  pgtype.Timestamptz
	)

	err := row.Scan(
		&grant.ID,
		&grant.ChallengeID,
		&grant.UserID,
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
		return domainrecovery.Grant{}, err
	}

	grant.Status = domainrecovery.GrantStatus(status)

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

func accountRecoveryGrantTerminalError(
	status domainrecovery.GrantStatus,
) error {
	switch status {
	case domainrecovery.GrantStatusConsumed:
		return domainrecovery.ErrGrantConsumed

	case domainrecovery.GrantStatusExpired:
		return domainrecovery.ErrGrantExpired

	case domainrecovery.GrantStatusRevoked:
		return domainrecovery.ErrGrantRevoked

	default:
		return domainrecovery.ErrGrantConflict
	}
}

func mapAccountRecoveryGrantPostgresError(err error) error {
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
		case "auth_account_recovery_grants_challenge_uq":
			return domainrecovery.ErrGrantConsumed

		case "auth_account_recovery_grants_active_user_uq":
			return domainrecovery.ErrGrantAlreadyActive

		case "auth_account_recovery_grants_digest_uq":
			return domainrecovery.ErrGrantConflict
		}

		return domainrecovery.ErrGrantConflict

	case "23503":
		switch pgErr.ConstraintName {
		case "auth_account_recovery_grants_user_fk",
			"auth_account_recovery_grants_consumed_user_fk":
			return domainrecovery.ErrRecoveryAccountNotFound

		case "auth_account_recovery_grants_challenge_fk":
			return domainrecovery.ErrGrantSourceNotVerified

		default:
			return domainrecovery.ErrGrantSourceNotVerified
		}

	case "23514":
		return domainrecovery.ErrGrantConflict

	case "22P02":
		return domainrecovery.ErrInvalidGrantRequest
	}

	return fmt.Errorf(
		"account recovery grant persistence error: %w",
		err,
	)
}
