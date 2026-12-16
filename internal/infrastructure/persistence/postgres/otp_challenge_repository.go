package postgres

import (
	"bytes"
	"context"
	"errors"
	"fmt"
	"strings"
	"time"

	appauth "FB/internal/application/auth"
	domainotp "FB/internal/domain/otp"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
	"github.com/jackc/pgx/v5/pgtype"
	"github.com/jackc/pgx/v5/pgxpool"
)

type OTPChallengeRepository struct {
	pool *pgxpool.Pool
}

var _ appauth.OTPChallengeRepository = (*OTPChallengeRepository)(nil)

func NewOTPChallengeRepository(pool *pgxpool.Pool) *OTPChallengeRepository {
	return &OTPChallengeRepository{pool: pool}
}

const otpChallengeSelect = `
SELECT
	c.id::text,
	c.purpose,
	c.email,
	COALESCE(c.user_id::text, ''),
	c.code_digest,
	c.status,
	c.attempt_count,
	c.resend_count,
	c.code_generation,
	c.created_at,
	c.updated_at,
	c.last_sent_at,
	c.expires_at,
	c.verified_at,
	c.consumed_at,
	COALESCE(d.delivery_kind, ''),
	COALESCE(d.status, ''),
	COALESCE(d.generation, 0),
	d.failed_at
FROM public.auth_email_otp_challenges c
LEFT JOIN LATERAL (
	SELECT
		delivery_kind,
		status,
		generation,
		failed_at
	FROM public.auth_email_otp_deliveries
	WHERE challenge_id = c.id
	ORDER BY created_at DESC, id DESC
	LIMIT 1
) d ON TRUE
`

func (r *OTPChallengeRepository) FindLatestByIdentity(
	ctx context.Context,
	purpose domainotp.Purpose,
	email string,
	userID string,
) (domainotp.Challenge, bool, error) {
	if err := r.validate(); err != nil {
		return domainotp.Challenge{}, false, err
	}

	if !purpose.Valid() || email == "" {
		return domainotp.Challenge{}, false, domainotp.ErrInvalidChallengeRequest
	}

	const query = otpChallengeSelect + `
WHERE c.purpose = $1
  AND c.email = $2
  AND c.user_id IS NOT DISTINCT FROM NULLIF($3, '')::uuid
  AND c.status NOT IN ('CONSUMED', 'SUPERSEDED')
ORDER BY c.created_at DESC, c.id DESC
LIMIT 1
`

	challenge, err := scanOTPChallenge(
		r.pool.QueryRow(ctx, query, purpose, email, userID),
	)
	if errors.Is(err, pgx.ErrNoRows) {
		return domainotp.Challenge{}, false, nil
	}
	if err != nil {
		return domainotp.Challenge{}, false, mapOTPPostgresError(
			fmt.Errorf("find latest OTP challenge: %w", err),
		)
	}

	return challenge, true, nil
}

func (r *OTPChallengeRepository) FindByID(
	ctx context.Context,
	challengeID string,
) (domainotp.Challenge, error) {
	if err := r.validate(); err != nil {
		return domainotp.Challenge{}, err
	}
	if challengeID == "" {
		return domainotp.Challenge{}, domainotp.ErrInvalidChallengeRequest
	}

	const query = otpChallengeSelect + `
WHERE c.id = $1::uuid
`

	challenge, err := scanOTPChallenge(
		r.pool.QueryRow(ctx, query, challengeID),
	)
	if errors.Is(err, pgx.ErrNoRows) {
		return domainotp.Challenge{}, domainotp.ErrChallengeNotFound
	}
	if err != nil {
		return domainotp.Challenge{}, mapOTPPostgresError(
			fmt.Errorf("find OTP challenge by ID: %w", err),
		)
	}

	return challenge, nil
}
func (r *OTPChallengeRepository) FindIdentityLimits(
	ctx context.Context,
	purpose domainotp.Purpose,
	email string,
) (appauth.OTPIdentityLimits, error) {
	if err := r.validate(); err != nil {
		return appauth.OTPIdentityLimits{}, err
	}
	if !purpose.Valid() || email == "" {
		return appauth.OTPIdentityLimits{}, domainotp.ErrInvalidChallengeRequest
	}
	var limits appauth.OTPIdentityLimits
	var windowStart, lastSent, verificationWindowStart, blockedUntil pgtype.Timestamptz
	err := r.pool.QueryRow(ctx, `
SELECT resend_count, resend_window_started_at, last_sent_at,
       verification_fail_count, verification_window_started_at, verification_blocked_until
FROM public.auth_email_otp_limits
WHERE purpose = $1 AND email = $2
`, purpose, email).Scan(
		&limits.ResendCount, &windowStart, &lastSent,
		&limits.VerificationFailCount, &verificationWindowStart, &blockedUntil,
	)
	if errors.Is(err, pgx.ErrNoRows) {
		return appauth.OTPIdentityLimits{}, nil
	}
	if err != nil {
		return appauth.OTPIdentityLimits{}, mapOTPPostgresError(fmt.Errorf("find OTP identity limits: %w", err))
	}
	if windowStart.Valid { limits.ResendWindowStartedAt = windowStart.Time.UTC() }
	if lastSent.Valid { limits.LastSentAt = lastSent.Time.UTC() }
	if verificationWindowStart.Valid { limits.VerificationWindowStartedAt = verificationWindowStart.Time.UTC() }
	if blockedUntil.Valid { limits.VerificationBlockedUntil = blockedUntil.Time.UTC() }
	return limits, nil
}


func (r *OTPChallengeRepository) CreateWithInitialDelivery(
	ctx context.Context,
	challenge domainotp.Challenge,
	delivery domainotp.Delivery,
	resendLimit *appauth.OTPResendLimitCommand,
) error {
	if err := r.validate(); err != nil {
		return err
	}
	if err := validateInitialOTP(challenge, delivery); err != nil {
		return err
	}

	tx, err := r.pool.BeginTx(ctx, pgx.TxOptions{})
	if err != nil {
		return fmt.Errorf("begin initial OTP transaction: %w", err)
	}
	defer rollbackOTPTransaction(ctx, tx)

	// A previously verified recovery challenge cannot be resumed to mint a
	// grant without another OTP. Retire it in the same transaction that
	// creates the replacement challenge, preserving the active-identity index.
	if challenge.Purpose == domainotp.PurposeAccountRecovery {
		_, err = tx.Exec(
			ctx,
			`
UPDATE public.auth_email_otp_challenges
SET
	status = 'SUPERSEDED',
	code_digest = NULL,
	updated_at = $3
WHERE purpose = 'ACCOUNT_RECOVERY'
  AND email = $1
  AND user_id = $2::uuid
  AND status = 'VERIFIED'
`,
			challenge.Email,
			challenge.UserID,
			challenge.UpdatedAt,
		)
		if err != nil {
			return mapOTPPostgresError(
				fmt.Errorf("supersede previously verified recovery challenge: %w", err),
			)
		}
	}

	const insertChallenge = `
INSERT INTO public.auth_email_otp_challenges (
	id,
	purpose,
	email,
	user_id,
	code_digest,
	status,
	attempt_count,
	resend_count,
	code_generation,
	created_at,
	updated_at,
	last_sent_at,
	expires_at
)
VALUES (
	$1::uuid,
	$2,
	$3,
	NULLIF($4, '')::uuid,
	NULL,
	'DELIVERY_PENDING',
	0,
	0,
	1,
	$5,
	$6,
	NULL,
	NULL
)
`

	_, err = tx.Exec(
		ctx,
		insertChallenge,
		challenge.ID,
		challenge.Purpose,
		challenge.Email,
		challenge.UserID,
		challenge.CreatedAt,
		challenge.UpdatedAt,
	)
	if err != nil {
		return mapOTPPostgresError(err)
	}

	if err := insertOTPDelivery(ctx, tx, delivery); err != nil {
		return mapOTPPostgresError(err)
	}
	if resendLimit != nil {
		if err := recordOTPResendRequest(ctx, tx, challenge.Purpose, challenge.Email, *resendLimit); err != nil {
			return err
		}
	}

	if err := tx.Commit(ctx); err != nil {
		return fmt.Errorf("commit initial OTP transaction: %w", err)
	}

	return nil
}

func (r *OTPChallengeRepository) QueueResend(
	ctx context.Context,
	command appauth.OTPResendCommand,
) error {
	if err := r.validate(); err != nil {
		return err
	}
	if err := validateOTPResendCommand(command); err != nil {
		return err
	}

	tx, err := r.pool.BeginTx(ctx, pgx.TxOptions{})
	if err != nil {
		return fmt.Errorf("begin OTP resend transaction: %w", err)
	}
	defer rollbackOTPTransaction(ctx, tx)

	challenge, err := scanOTPChallenge(tx.QueryRow(
		ctx,
		otpChallengeSelect+`
WHERE c.id = $1::uuid
FOR UPDATE OF c
`,
		command.ChallengeID,
	))
	if errors.Is(err, pgx.ErrNoRows) {
		return domainotp.ErrChallengeNotFound
	}
	if err != nil {
		return mapOTPPostgresError(
			fmt.Errorf("lock OTP challenge for resend: %w", err),
		)
	}

	if challenge.Status != command.ExpectedStatus ||
		challenge.CodeGeneration != command.ExpectedGeneration {
		return domainotp.ErrChallengeConflict
	}

	if challenge.AttemptCount >= command.MaxAttempts {
		return domainotp.ErrChallengeLocked
	}

	if challenge.LatestDeliveryStatus.Active() {
		return domainotp.ErrDeliveryAlreadyPending
	}

	if challenge.LastSentAt.IsZero() {
		return domainotp.ErrChallengeUnavailable
	}

	if command.RequestedAt.Before(
		challenge.LastSentAt.Add(command.ResendCooldown),
	) {
		return domainotp.ErrResendCooldown
	}

	switch command.ExpectedStatus {
	case domainotp.StatusPending:
		if len(challenge.CodeDigest) != 32 ||
			!bytes.Equal(challenge.CodeDigest, command.ExpectedDigest) {
			return domainotp.ErrChallengeConflict
		}

		if challenge.ExpiresAt.IsZero() ||
			!command.RequestedAt.Before(challenge.ExpiresAt) {
			return domainotp.ErrChallengeExpired
		}

	case domainotp.StatusExpired:
		if len(challenge.CodeDigest) != 0 ||
			len(command.ExpectedDigest) != 0 {
			return domainotp.ErrChallengeConflict
		}

		tag, updateErr := tx.Exec(
			ctx,
			`
UPDATE public.auth_email_otp_challenges
SET
	status = 'DELIVERY_PENDING',
	updated_at = $2
WHERE id = $1::uuid
  AND status = 'EXPIRED'
`,
			command.ChallengeID,
			command.RequestedAt,
		)
		if updateErr != nil {
			return mapOTPPostgresError(updateErr)
		}
		if tag.RowsAffected() != 1 {
			return domainotp.ErrChallengeConflict
		}

	default:
		return domainotp.ErrChallengeNotPending
	}

	if err := validateOTPResendDelivery(command); err != nil {
		return err
	}

	if err := insertOTPDelivery(ctx, tx, command.Delivery); err != nil {
		return mapOTPPostgresError(err)
	}
	if err := recordOTPResendRequest(ctx, tx, challenge.Purpose, challenge.Email, appauth.OTPResendLimitCommand{
		RequestedAt: command.RequestedAt,
		ResendCooldown: command.ResendCooldown,
		MaxResends: command.MaxResends,
		Window: command.ResendWindow,
	}); err != nil {
		return err
	}

	if err := tx.Commit(ctx); err != nil {
		return fmt.Errorf("commit OTP resend transaction: %w", err)
	}

	return nil
}

func (r *OTPChallengeRepository) MarkExpired(
	ctx context.Context,
	challengeID string,
	expectedGeneration int64,
	now time.Time,
) error {
	if err := r.validate(); err != nil {
		return err
	}
	if challengeID == "" || expectedGeneration < 1 || now.IsZero() {
		return domainotp.ErrInvalidChallengeRequest
	}

	tx, err := r.pool.BeginTx(ctx, pgx.TxOptions{})
	if err != nil {
		return fmt.Errorf("begin OTP expiration transaction: %w", err)
	}
	defer rollbackOTPTransaction(ctx, tx)

	var (
		status     string
		generation int64
		expiresAt  pgtype.Timestamptz
	)

	err = tx.QueryRow(
		ctx,
		`
SELECT status, code_generation, expires_at
FROM public.auth_email_otp_challenges
WHERE id = $1::uuid
FOR UPDATE
`,
		challengeID,
	).Scan(&status, &generation, &expiresAt)

	if errors.Is(err, pgx.ErrNoRows) {
		return domainotp.ErrChallengeNotFound
	}
	if err != nil {
		return mapOTPPostgresError(
			fmt.Errorf("lock OTP challenge for expiration: %w", err),
		)
	}

	if status != string(domainotp.StatusPending) ||
		generation != expectedGeneration {
		return domainotp.ErrChallengeConflict
	}

	if !expiresAt.Valid || now.Before(expiresAt.Time) {
		return domainotp.ErrChallengeConflict
	}

	var active bool
	err = tx.QueryRow(
		ctx,
		`
SELECT EXISTS (
	SELECT 1
	FROM public.auth_email_otp_deliveries
	WHERE challenge_id = $1::uuid
	  AND status IN ('QUEUED', 'PROCESSING')
)
`,
		challengeID,
	).Scan(&active)
	if err != nil {
		return fmt.Errorf("check active OTP delivery: %w", err)
	}
	if active {
		return domainotp.ErrDeliveryAlreadyPending
	}

	tag, err := tx.Exec(
		ctx,
		`
UPDATE public.auth_email_otp_challenges
SET
	status = 'EXPIRED',
	code_digest = NULL,
	updated_at = $2
WHERE id = $1::uuid
  AND status = 'PENDING'
  AND code_generation = $3
`,
		challengeID,
		now,
		expectedGeneration,
	)
	if err != nil {
		return mapOTPPostgresError(err)
	}
	if tag.RowsAffected() != 1 {
		return domainotp.ErrChallengeConflict
	}

	if err := tx.Commit(ctx); err != nil {
		return fmt.Errorf("commit OTP expiration: %w", err)
	}

	return nil
}

func (r *OTPChallengeRepository) RecordFailedAttempt(
	ctx context.Context,
	challengeID string,
	expectedGeneration int64,
	expectedDigest []byte,
	maxAttempts int,
	verificationWindow time.Duration,
	verificationLockCooldown time.Duration,
	now time.Time,
) (bool, error) {
	if err := r.validate(); err != nil {
		return false, err
	}
	if challengeID == "" || expectedGeneration < 1 || len(expectedDigest) != 32 ||
		maxAttempts <= 0 || verificationWindow <= 0 || verificationLockCooldown <= 0 || now.IsZero() {
		return false, domainotp.ErrInvalidChallengeRequest
	}

	tx, err := r.pool.BeginTx(ctx, pgx.TxOptions{})
	if err != nil {
		return false, fmt.Errorf("begin OTP attempt transaction: %w", err)
	}
	defer rollbackOTPTransaction(ctx, tx)

	var status, purpose, email string
	var generation int64
	var digest []byte
	var attempts int
	var expiresAt pgtype.Timestamptz
	err = tx.QueryRow(ctx, `
SELECT status, purpose, email, code_generation, code_digest, attempt_count, expires_at
FROM public.auth_email_otp_challenges
WHERE id = $1::uuid
FOR UPDATE
`, challengeID).Scan(&status, &purpose, &email, &generation, &digest, &attempts, &expiresAt)
	if errors.Is(err, pgx.ErrNoRows) {
		return false, domainotp.ErrChallengeNotFound
	}
	if err != nil {
		return false, mapOTPPostgresError(fmt.Errorf("lock OTP challenge for failed attempt: %w", err))
	}
	if status != string(domainotp.StatusPending) || generation != expectedGeneration || !bytes.Equal(digest, expectedDigest) {
		return false, domainotp.ErrChallengeConflict
	}
	if !expiresAt.Valid || !now.Before(expiresAt.Time) {
		return false, domainotp.ErrChallengeExpired
	}

	// Preserve the repository's global lock order:
	// challenge -> delivery rows -> identity limiter row.
	deliveryRows, err := tx.Query(ctx, `
SELECT id
FROM public.auth_email_otp_deliveries
WHERE challenge_id = $1::uuid
ORDER BY id
FOR UPDATE
`, challengeID)
	if err != nil {
		return false, mapOTPPostgresError(fmt.Errorf("lock OTP deliveries before identity limits: %w", err))
	}
	for deliveryRows.Next() {
		var deliveryID string
		if scanErr := deliveryRows.Scan(&deliveryID); scanErr != nil {
			deliveryRows.Close()
			return false, mapOTPPostgresError(fmt.Errorf("scan locked OTP delivery: %w", scanErr))
		}
	}
	rowsErr := deliveryRows.Err()
	deliveryRows.Close()
	if rowsErr != nil {
		return false, mapOTPPostgresError(fmt.Errorf("iterate locked OTP deliveries: %w", rowsErr))
	}

	_, err = tx.Exec(ctx, `
INSERT INTO public.auth_email_otp_limits (purpose, email, updated_at)
VALUES ($1, $2, $3)
ON CONFLICT (purpose, email) DO NOTHING
`, purpose, email, now)
	if err != nil {
		return false, mapOTPPostgresError(fmt.Errorf("create OTP identity limits: %w", err))
	}

	var verifyCount int
	var verifyWindowStart, blockedUntil pgtype.Timestamptz
	err = tx.QueryRow(ctx, `
SELECT verification_fail_count, verification_window_started_at, verification_blocked_until
FROM public.auth_email_otp_limits
WHERE purpose = $1 AND email = $2
FOR UPDATE
`, purpose, email).Scan(&verifyCount, &verifyWindowStart, &blockedUntil)
	if err != nil {
		return false, mapOTPPostgresError(fmt.Errorf("lock OTP verification limits: %w", err))
	}
	if blockedUntil.Valid && now.Before(blockedUntil.Time) {
		return false, domainotp.NewChallengeLockedError(blockedUntil.Time.Sub(now))
	}

	windowStart := now
	windowExpired := !verifyWindowStart.Valid
	if verifyWindowStart.Valid && now.Before(verifyWindowStart.Time.Add(verificationWindow)) {
		windowStart = verifyWindowStart.Time
	} else {
		verifyCount = 0
		windowExpired = true
	}
	verifyCount++
	attempts++
	challengeLocked := attempts >= maxAttempts
	verificationLocked := verifyCount >= maxAttempts || challengeLocked

	if challengeLocked {
		_, err = tx.Exec(ctx, `
UPDATE public.auth_email_otp_challenges
SET attempt_count = $2, status = 'LOCKED', code_digest = NULL, updated_at = $3
WHERE id = $1::uuid
`, challengeID, attempts, now)
	} else {
		_, err = tx.Exec(ctx, `
UPDATE public.auth_email_otp_challenges
SET attempt_count = $2, updated_at = $3
WHERE id = $1::uuid
`, challengeID, attempts, now)
	}
	if err != nil {
		return false, mapOTPPostgresError(err)
	}

	if challengeLocked {
		_, err = tx.Exec(ctx, `
UPDATE public.auth_email_otp_deliveries
SET status = 'CANCELLED', sent_at = NULL, failed_at = NULL,
    locked_until = NULL, lease_token = NULL,
    last_error_code = 'OTP_MAX_ATTEMPTS_REACHED', updated_at = $2
WHERE challenge_id = $1::uuid AND status IN ('QUEUED', 'PROCESSING')
`, challengeID, now)
		if err != nil {
			return false, mapOTPPostgresError(fmt.Errorf("cancel OTP deliveries for locked challenge: %w", err))
		}
	}

	var blockedUntilValue any
	if verificationLocked {
		blockedUntilValue = now.Add(verificationLockCooldown)
	}
	_, err = tx.Exec(ctx, `
UPDATE public.auth_email_otp_limits
SET verification_fail_count = $3,
    verification_window_started_at = $4,
    verification_blocked_until = CASE
        WHEN $5::timestamptz IS NOT NULL THEN $5
        WHEN $6 THEN NULL
        ELSE verification_blocked_until
    END,
    updated_at = $7
WHERE purpose = $1 AND email = $2
`, purpose, email, verifyCount, windowStart, blockedUntilValue, windowExpired, now)
	if err != nil {
		return false, mapOTPPostgresError(fmt.Errorf("update OTP identity verification limits: %w", err))
	}

	if err := tx.Commit(ctx); err != nil {
		return false, fmt.Errorf("commit OTP failed attempt: %w", err)
	}
	return verificationLocked, nil
}

func (r *OTPChallengeRepository) MarkVerified(
	ctx context.Context,
	challengeID string,
	expectedGeneration int64,
	expectedDigest []byte,
	now time.Time,
) error {
	if err := r.validate(); err != nil {
		return err
	}
	if challengeID == "" ||
		expectedGeneration < 1 ||
		len(expectedDigest) != 32 ||
		now.IsZero() {
		return domainotp.ErrInvalidChallengeRequest
	}

	tx, err := r.pool.BeginTx(ctx, pgx.TxOptions{})
	if err != nil {
		return fmt.Errorf("begin OTP verification transaction: %w", err)
	}
	defer rollbackOTPTransaction(ctx, tx)

	var (
		status string
		purpose string
		email string
		generation int64
		digest []byte
		expiresAt pgtype.Timestamptz
	)
	err = tx.QueryRow(ctx, `
SELECT status, purpose, email, code_generation, code_digest, expires_at
FROM public.auth_email_otp_challenges
WHERE id = $1::uuid
FOR UPDATE
`, challengeID).Scan(&status, &purpose, &email, &generation, &digest, &expiresAt)

	if errors.Is(err, pgx.ErrNoRows) {
		return domainotp.ErrChallengeNotFound
	}
	if err != nil {
		return mapOTPPostgresError(
			fmt.Errorf("lock OTP challenge for verification: %w", err),
		)
	}

	if status != string(domainotp.StatusPending) ||
		generation != expectedGeneration ||
		!bytes.Equal(digest, expectedDigest) {
		return domainotp.ErrChallengeConflict
	}

	if !expiresAt.Valid || !now.Before(expiresAt.Time) {
		return domainotp.ErrChallengeExpired
	}

	// The challenge row is locked before delivery rows. Worker completion
	// uses the same lock order to avoid a challenge/delivery deadlock.
	//
	// Cancelling PROCESSING deliveries invalidates their lease. A worker
	// that finishes SMTP afterward cannot commit the delivery because
	// its status is no longer PROCESSING.
	_, err = tx.Exec(
		ctx,
		`
UPDATE public.auth_email_otp_deliveries
SET
	status = 'CANCELLED',
	locked_until = NULL,
	lease_token = NULL,
	updated_at = $2,
	last_error_code = NULL
WHERE challenge_id = $1::uuid
  AND status IN ('QUEUED', 'PROCESSING')
`,
		challengeID,
		now,
	)
	if err != nil {
		return mapOTPPostgresError(err)
	}

	tag, err := tx.Exec(
		ctx,
		`
UPDATE public.auth_email_otp_challenges
SET
	status = 'VERIFIED',
	code_digest = NULL,
	verified_at = $2,
	updated_at = $2
WHERE id = $1::uuid
  AND status = 'PENDING'
  AND code_generation = $3
`,
		challengeID,
		now,
		expectedGeneration,
	)
	if err != nil {
		return mapOTPPostgresError(err)
	}
	if tag.RowsAffected() != 1 {
		return domainotp.ErrChallengeConflict
	}
	_, err = tx.Exec(ctx, `
UPDATE public.auth_email_otp_limits
SET verification_fail_count = 0,
    verification_window_started_at = NULL,
    verification_blocked_until = NULL,
    updated_at = $3
WHERE purpose = $1 AND email = $2
`, purpose, email, now)
	if err != nil {
		return mapOTPPostgresError(fmt.Errorf("reset OTP verification limits after success: %w", err))
	}

	if err := tx.Commit(ctx); err != nil {
		return fmt.Errorf("commit OTP verification: %w", err)
	}

	return nil
}

func (r *OTPChallengeRepository) RequeueFailedDelivery(
	ctx context.Context,
	challengeID string,
	expectedDeliveryGeneration int64,
	retryCooldown time.Duration,
	now time.Time,
) error {
	if err := r.validate(); err != nil {
		return err
	}
	if challengeID == "" ||
		expectedDeliveryGeneration < 1 ||
		retryCooldown <= 0 ||
		now.IsZero() {
		return domainotp.ErrInvalidChallengeRequest
	}

	tx, err := r.pool.BeginTx(ctx, pgx.TxOptions{})
	if err != nil {
		return fmt.Errorf("begin OTP delivery requeue transaction: %w", err)
	}
	defer rollbackOTPTransaction(ctx, tx)

	var (
		challengeStatus string
		challengeExpiry pgtype.Timestamptz
		challengeDigest []byte
		challengeGen    int64
	)

	err = tx.QueryRow(
		ctx,
		`
SELECT status, expires_at, code_digest, code_generation
FROM public.auth_email_otp_challenges
WHERE id = $1::uuid
FOR UPDATE
`,
		challengeID,
	).Scan(
		&challengeStatus,
		&challengeExpiry,
		&challengeDigest,
		&challengeGen,
	)

	if errors.Is(err, pgx.ErrNoRows) {
		return domainotp.ErrChallengeNotFound
	}
	if err != nil {
		return mapOTPPostgresError(
			fmt.Errorf("lock OTP challenge for delivery retry: %w", err),
		)
	}

	var (
		deliveryID         string
		deliveryKind       string
		deliveryStatus     string
		expectedStatus     string
		expectedGeneration int64
		expectedDigest     []byte
		deliveryGeneration int64
		failedAt           pgtype.Timestamptz
	)

	err = tx.QueryRow(
		ctx,
		`
SELECT
	id::text,
	delivery_kind,
	status,
	expected_status,
	expected_generation,
	expected_code_digest,
	generation,
	failed_at
FROM public.auth_email_otp_deliveries
WHERE challenge_id = $1::uuid
ORDER BY created_at DESC, id DESC
LIMIT 1
FOR UPDATE
`,
		challengeID,
	).Scan(
		&deliveryID,
		&deliveryKind,
		&deliveryStatus,
		&expectedStatus,
		&expectedGeneration,
		&expectedDigest,
		&deliveryGeneration,
		&failedAt,
	)

	if errors.Is(err, pgx.ErrNoRows) {
		return domainotp.ErrChallengeNotFound
	}
	if err != nil {
		return mapOTPPostgresError(
			fmt.Errorf("lock latest OTP delivery: %w", err),
		)
	}

	if deliveryStatus != string(domainotp.DeliveryFailed) ||
		deliveryGeneration != expectedDeliveryGeneration ||
		!failedAt.Valid {
		return domainotp.ErrChallengeConflict
	}

	if expectedGeneration != challengeGen {
		return domainotp.ErrChallengeConflict
	}

	var databaseNow time.Time
	if err := tx.QueryRow(ctx, `SELECT clock_timestamp()`).Scan(&databaseNow); err != nil {
		return mapOTPPostgresError(
			fmt.Errorf("read PostgreSQL clock for OTP delivery retry: %w", err),
		)
	}
	if databaseNow.Before(failedAt.Time.Add(retryCooldown)) {
		return domainotp.ErrDeliveryRetryCooldown
	}

	prepareExpiredRetry := false

	switch domainotp.Status(challengeStatus) {
	case domainotp.StatusDeliveryPending:
		switch {
		case deliveryKind == string(domainotp.DeliveryInitial) &&
			expectedStatus == string(domainotp.StatusDeliveryPending) &&
			deliveryGeneration == 1 &&
			challengeGen == 1 &&
			len(expectedDigest) == 0 &&
			len(challengeDigest) == 0:
			// Initial delivery failed. Requeue the same initial payload.

		case deliveryKind == string(domainotp.DeliveryResend) &&
			expectedStatus == string(domainotp.StatusExpired) &&
			len(expectedDigest) == 0 &&
			len(challengeDigest) == 0:
			// A resend from an already expired challenge failed.
			// The challenge is already DELIVERY_PENDING.

		default:
			return domainotp.ErrChallengeConflict
		}

	case domainotp.StatusPending:
		if deliveryKind != string(domainotp.DeliveryResend) ||
			expectedStatus != string(domainotp.StatusPending) ||
			len(challengeDigest) != 32 ||
			!bytes.Equal(challengeDigest, expectedDigest) {
			return domainotp.ErrChallengeConflict
		}

		if !challengeExpiry.Valid || !now.Before(challengeExpiry.Time) {
			prepareExpiredRetry = true
		}

	case domainotp.StatusExpired:
		if deliveryKind != string(domainotp.DeliveryResend) {
			return domainotp.ErrChallengeConflict
		}

		if expectedStatus != string(domainotp.StatusPending) &&
			expectedStatus != string(domainotp.StatusExpired) {
			return domainotp.ErrChallengeConflict
		}

		if len(challengeDigest) != 0 {
			return domainotp.ErrChallengeConflict
		}

		prepareExpiredRetry = true

	default:
		return domainotp.ErrChallengeNotPending
	}

	if prepareExpiredRetry {
		if challengeStatus == string(domainotp.StatusPending) {
			tag, updateErr := tx.Exec(
				ctx,
				`
UPDATE public.auth_email_otp_challenges
SET
	status = 'EXPIRED',
	code_digest = NULL,
	updated_at = $2
WHERE id = $1::uuid
  AND status = 'PENDING'
`,
				challengeID,
				now,
			)
			if updateErr != nil {
				return mapOTPPostgresError(updateErr)
			}
			if tag.RowsAffected() != 1 {
				return domainotp.ErrChallengeConflict
			}
		}

		tag, updateErr := tx.Exec(
			ctx,
			`
UPDATE public.auth_email_otp_challenges
SET
	status = 'DELIVERY_PENDING',
	updated_at = $2
WHERE id = $1::uuid
  AND status = 'EXPIRED'
`,
			challengeID,
			now,
		)
		if updateErr != nil {
			return mapOTPPostgresError(updateErr)
		}
		if tag.RowsAffected() != 1 {
			return domainotp.ErrChallengeConflict
		}
	}

	// If the old active OTP expired while a resend delivery was failing,
	// its old digest is no longer an expected active digest. The delivery
	// still carries the same new OTP payload and generation.
	//
	// Normalize its precondition so the worker can complete against the
	// DELIVERY_PENDING challenge state.
	normalizeExpectedState := prepareExpiredRetry ||
		(domainotp.Status(challengeStatus) == domainotp.StatusExpired)

	if normalizeExpectedState {
		expectedStatus = string(domainotp.StatusExpired)
		expectedDigest = nil
	}

	tag, err := tx.Exec(
		ctx,
		`
UPDATE public.auth_email_otp_deliveries
SET
	expected_status = $2,
	expected_code_digest = $3,
	status = 'QUEUED',
	available_at = $4,
	locked_until = NULL,
	lease_token = NULL,
	failed_at = NULL,
	sent_at = NULL,
	last_error_code = NULL,
	updated_at = $4
WHERE id = $1::uuid
  AND status = 'FAILED'
`,
		deliveryID,
		expectedStatus,
		otpNullableBytes(expectedDigest),
		now,
	)
	if err != nil {
		return mapOTPPostgresError(err)
	}
	if tag.RowsAffected() != 1 {
		return domainotp.ErrChallengeConflict
	}

	if err := tx.Commit(ctx); err != nil {
		return fmt.Errorf("commit OTP delivery retry: %w", err)
	}

	return nil
}

func recordOTPResendRequest(
	ctx context.Context,
	tx pgx.Tx,
	purpose domainotp.Purpose,
	email string,
	command appauth.OTPResendLimitCommand,
) error {
	if command.RequestedAt.IsZero() || command.ResendCooldown <= 0 || command.Window <= 0 {
		return domainotp.ErrInvalidChallengeRequest
	}
	if command.MaxResends <= 0 {
		return domainotp.ErrResendLimit
	}

	_, err := tx.Exec(ctx, `
INSERT INTO public.auth_email_otp_limits (purpose, email, updated_at)
VALUES ($1, $2, $3)
ON CONFLICT (purpose, email) DO NOTHING
`, purpose, email, command.RequestedAt)
	if err != nil {
		return mapOTPPostgresError(fmt.Errorf("create OTP identity limit row: %w", err))
	}

	var count int
	var windowStart, lastSent pgtype.Timestamptz
	err = tx.QueryRow(ctx, `
SELECT resend_count, resend_window_started_at, last_sent_at
FROM public.auth_email_otp_limits
WHERE purpose = $1 AND email = $2
FOR UPDATE
`, purpose, email).Scan(&count, &windowStart, &lastSent)
	if err != nil {
		return mapOTPPostgresError(fmt.Errorf("lock OTP identity limit row: %w", err))
	}

	if lastSent.Valid && command.RequestedAt.Before(lastSent.Time.Add(command.ResendCooldown)) {
		return domainotp.ErrResendCooldown
	}

	startedAt := command.RequestedAt
	if windowStart.Valid && command.RequestedAt.Before(windowStart.Time.Add(command.Window)) {
		startedAt = windowStart.Time
	} else {
		count = 0
	}
	if count >= command.MaxResends {
		return domainotp.NewResendRateLimitedError(startedAt.Add(command.Window).Sub(command.RequestedAt))
	}

	_, err = tx.Exec(ctx, `
UPDATE public.auth_email_otp_limits
SET resend_count = $3, resend_window_started_at = $4, updated_at = $5
WHERE purpose = $1 AND email = $2
`, purpose, email, count+1, startedAt, command.RequestedAt)
	if err != nil {
		return mapOTPPostgresError(fmt.Errorf("increment OTP resend limit: %w", err))
	}
	return nil
}

func (r *OTPChallengeRepository) validate() error {
	if r == nil || r.pool == nil {
		return errors.New("OTP challenge repository database pool is nil")
	}
	return nil
}

func validateOTPResendCommand(
	command appauth.OTPResendCommand,
) error {
	if command.ChallengeID == "" ||
		!command.ExpectedStatus.Valid() ||
		command.ExpectedGeneration < 1 ||
		command.ResendCooldown <= 0 ||
		command.ResendWindow <= 0 ||
		command.MaxResends < 0 ||
		command.MaxAttempts <= 0 ||
		command.RequestedAt.IsZero() {
		return domainotp.ErrInvalidChallengeRequest
	}

	if command.ExpectedStatus != domainotp.StatusPending &&
		command.ExpectedStatus != domainotp.StatusExpired {
		return domainotp.ErrInvalidChallengeRequest
	}

	if command.ExpectedStatus == domainotp.StatusPending &&
		len(command.ExpectedDigest) != 32 {
		return domainotp.ErrInvalidChallengeRequest
	}

	if command.ExpectedStatus == domainotp.StatusExpired &&
		len(command.ExpectedDigest) != 0 {
		return domainotp.ErrInvalidChallengeRequest
	}

	return nil
}

func validateOTPResendDelivery(
	command appauth.OTPResendCommand,
) error {
	delivery := command.Delivery

	if delivery.ID == "" ||
		delivery.ChallengeID != command.ChallengeID ||
		delivery.Kind != domainotp.DeliveryResend ||
		delivery.Status != domainotp.DeliveryQueued ||
		delivery.Generation != command.ExpectedGeneration+1 ||
		delivery.ExpectedGeneration != command.ExpectedGeneration ||
		delivery.ExpectedStatus != command.ExpectedStatus ||
		!bytes.Equal(delivery.ExpectedCodeDigest, command.ExpectedDigest) ||
		len(delivery.CodeDigest) != 32 ||
		strings.TrimSpace(delivery.EncryptedCode.KeyID) == "" ||
		len(delivery.EncryptedCode.Nonce) != 12 ||
		len(delivery.EncryptedCode.Ciphertext) < 22 ||
		len(delivery.EncryptedCode.Ciphertext) > 512 ||
		delivery.AvailableAt.IsZero() ||
		delivery.CreatedAt.IsZero() ||
		delivery.UpdatedAt.IsZero() {
		return domainotp.ErrInvalidChallengeRequest
	}

	return nil
}

func validateInitialOTP(
	challenge domainotp.Challenge,
	delivery domainotp.Delivery,
) error {
	if challenge.ID == "" ||
		!challenge.Purpose.Valid() ||
		challenge.Email == "" ||
		challenge.Status != domainotp.StatusDeliveryPending ||
		challenge.CodeGeneration != 1 ||
		challenge.AttemptCount != 0 ||
		challenge.ResendCount != 0 ||
		len(challenge.CodeDigest) != 0 ||
		!challenge.LastSentAt.IsZero() ||
		!challenge.ExpiresAt.IsZero() ||
		challenge.VerifiedAt != nil ||
		challenge.ConsumedAt != nil ||
		challenge.CreatedAt.IsZero() ||
		challenge.UpdatedAt.IsZero() {
		return domainotp.ErrInvalidChallengeRequest
	}

	if delivery.ID == "" ||
		delivery.ChallengeID != challenge.ID ||
		delivery.Kind != domainotp.DeliveryInitial ||
		delivery.Status != domainotp.DeliveryQueued ||
		delivery.Generation != 1 ||
		delivery.ExpectedStatus != domainotp.StatusDeliveryPending ||
		delivery.ExpectedGeneration != 1 ||
		len(delivery.ExpectedCodeDigest) != 0 ||
		len(delivery.CodeDigest) != 32 ||
		strings.TrimSpace(delivery.EncryptedCode.KeyID) == "" ||
		len(delivery.EncryptedCode.Nonce) != 12 ||
		len(delivery.EncryptedCode.Ciphertext) < 22 ||
		len(delivery.EncryptedCode.Ciphertext) > 512 ||
		delivery.AvailableAt.IsZero() ||
		delivery.CreatedAt.IsZero() ||
		delivery.UpdatedAt.IsZero() {
		return domainotp.ErrInvalidChallengeRequest
	}

	switch challenge.Purpose {
	case domainotp.PurposeRegistration:
		if challenge.UserID != "" {
			return domainotp.ErrInvalidChallengeRequest
		}

	case domainotp.PurposeAccountRecovery:
		if challenge.UserID == "" {
			return domainotp.ErrInvalidChallengeRequest
		}
	}

	return nil
}

func scanOTPChallenge(row pgx.Row) (domainotp.Challenge, error) {
	var (
		challenge domainotp.Challenge
		purpose   string
		status    string
		kind      string
		delivery  string
		userID    string
		lastSent  pgtype.Timestamptz
		expires   pgtype.Timestamptz
		verified  pgtype.Timestamptz
		consumed  pgtype.Timestamptz
		failed    pgtype.Timestamptz
	)

	err := row.Scan(
		&challenge.ID,
		&purpose,
		&challenge.Email,
		&userID,
		&challenge.CodeDigest,
		&status,
		&challenge.AttemptCount,
		&challenge.ResendCount,
		&challenge.CodeGeneration,
		&challenge.CreatedAt,
		&challenge.UpdatedAt,
		&lastSent,
		&expires,
		&verified,
		&consumed,
		&kind,
		&delivery,
		&challenge.LatestDeliveryGeneration,
		&failed,
	)
	if err != nil {
		return domainotp.Challenge{}, err
	}

	challenge.Purpose = domainotp.Purpose(purpose)
	challenge.Status = domainotp.Status(status)
	challenge.UserID = userID
	challenge.LatestDeliveryKind = domainotp.DeliveryKind(kind)
	challenge.LatestDeliveryStatus = domainotp.DeliveryStatus(delivery)

	if lastSent.Valid {
		challenge.LastSentAt = lastSent.Time
	}
	if expires.Valid {
		challenge.ExpiresAt = expires.Time
	}
	if verified.Valid {
		verifiedAt := verified.Time
		challenge.VerifiedAt = &verifiedAt
	}
	if consumed.Valid {
		consumedAt := consumed.Time
		challenge.ConsumedAt = &consumedAt
	}
	if failed.Valid {
		challenge.LastDeliveryFailedAt = failed.Time
	}

	return challenge, nil
}

func insertOTPDelivery(
	ctx context.Context,
	tx pgx.Tx,
	delivery domainotp.Delivery,
) error {
	_, err := tx.Exec(
		ctx,
		`
INSERT INTO public.auth_email_otp_deliveries (
	id,
	challenge_id,
	delivery_kind,
	generation,
	expected_status,
	expected_generation,
	expected_code_digest,
	code_digest,
	encryption_key_id,
	code_nonce,
	code_ciphertext,
	status,
	attempt_count,
	available_at,
	created_at,
	updated_at
)
VALUES (
	$1::uuid,
	$2::uuid,
	$3,
	$4,
	$5,
	$6,
	$7,
	$8,
	$9,
	$10,
	$11,
	'QUEUED',
	0,
	$12,
	$13,
	$14
)
`,
		delivery.ID,
		delivery.ChallengeID,
		delivery.Kind,
		delivery.Generation,
		delivery.ExpectedStatus,
		delivery.ExpectedGeneration,
		otpNullableBytes(delivery.ExpectedCodeDigest),
		delivery.CodeDigest,
		delivery.EncryptedCode.KeyID,
		delivery.EncryptedCode.Nonce,
		delivery.EncryptedCode.Ciphertext,
		delivery.AvailableAt,
		delivery.CreatedAt,
		delivery.UpdatedAt,
	)

	return err
}

func otpNullableBytes(value []byte) any {
	if len(value) == 0 {
		return nil
	}
	return value
}

func rollbackOTPTransaction(ctx context.Context, tx pgx.Tx) {
	_ = tx.Rollback(context.WithoutCancel(ctx))
}

func mapOTPPostgresError(err error) error {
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
		case "auth_email_otp_active_email_uq":
			return domainotp.ErrChallengeAlreadyActive
		case "auth_email_otp_delivery_active_uq":
			return domainotp.ErrDeliveryAlreadyPending
		case "auth_email_otp_delivery_challenge_generation_uq":
			return domainotp.ErrChallengeConflict
		}

	case "23503":
		switch pgErr.ConstraintName {
		case "auth_email_otp_user_fk":
			return domainotp.ErrRecoveryBindingInvalid
		case "auth_email_otp_delivery_challenge_fk":
			return domainotp.ErrChallengeNotFound
		}
		return domainotp.ErrChallengeNotFound

	case "23514":
		switch pgErr.ConstraintName {
		case "auth_email_otp_registration_email_available_chk":
			return domainotp.ErrEmailAlreadyRegistered

		case "auth_email_otp_recovery_user_binding_chk",
			"auth_email_otp_recovery_email_binding_chk":
			return domainotp.ErrRecoveryBindingInvalid

		case "auth_email_otp_delivery_active_uq":
			return domainotp.ErrDeliveryAlreadyPending
		}
		return domainotp.ErrChallengeConflict

	case "22P02":
		return domainotp.ErrInvalidChallengeRequest
	}

	return fmt.Errorf("OTP persistence error: %w", err)
}
