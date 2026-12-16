package postgres

import (
	"bytes"
	"context"
	"errors"
	"fmt"
	"time"

	appauth "FB/internal/application/auth"
	domainotp "FB/internal/domain/otp"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
	"github.com/jackc/pgx/v5/pgtype"
	"github.com/jackc/pgx/v5/pgxpool"
)

type OTPDeliveryRepository struct {
	pool *pgxpool.Pool
}

var _ appauth.OTPDeliveryWorkerRepository = (*OTPDeliveryRepository)(nil)

func NewOTPDeliveryRepository(pool *pgxpool.Pool) *OTPDeliveryRepository {
	return &OTPDeliveryRepository{pool: pool}
}

// ClaimNextDelivery claims one available delivery job.
//
// QUEUED jobs are claimable after available_at.
// PROCESSING jobs are reclaimable after their previous lease expires.
//
// FOR UPDATE SKIP LOCKED allows multiple workers to claim jobs concurrently
// without claiming the same delivery row.
// IsDeliveryClaimActive revalidates the lease and expected challenge
// state immediately before SMTP. It prevents a worker that lost its lease
// or whose challenge was locked/superseded from sending a stale OTP.
func (r *OTPDeliveryRepository) IsDeliveryClaimActive(
	ctx context.Context,
	deliveryID string,
	leaseToken string,
) (bool, error) {
	if err := r.validate(); err != nil {
		return false, err
	}
	if deliveryID == "" || leaseToken == "" {
		return false, domainotp.ErrInvalidChallengeRequest
	}
	var active bool
	err := r.pool.QueryRow(
		ctx,
		`
SELECT EXISTS (
	SELECT 1
	FROM public.auth_email_otp_deliveries d
	JOIN public.auth_email_otp_challenges c
	  ON c.id = d.challenge_id
	WHERE d.id = $1::uuid
	  AND d.status = 'PROCESSING'
	  AND d.lease_token::text = $2
	  AND d.locked_until > clock_timestamp()
	  AND (
	    c.status = d.expected_status
	    OR (
	      d.delivery_kind = 'RESEND'
	      AND d.expected_status = 'EXPIRED'
	      AND c.status = 'DELIVERY_PENDING'
	    )
	  )
	  AND c.code_generation = d.expected_generation
	  AND c.code_digest IS NOT DISTINCT FROM d.expected_code_digest
)
`,
		deliveryID,
		leaseToken,
	).Scan(&active)
	if err != nil {
		return false, mapOTPDeliveryPostgresError(
			fmt.Errorf("validate OTP delivery lease before SMTP: %w", err),
		)
	}
	return active, nil
}

func (r *OTPDeliveryRepository) ClaimNextDelivery(
	ctx context.Context,
	now time.Time,
	leaseDuration time.Duration,
) (domainotp.DeliveryJob, bool, error) {
	if err := r.validate(); err != nil {
		return domainotp.DeliveryJob{}, false, err
	}

	if now.IsZero() || leaseDuration <= 0 {
		return domainotp.DeliveryJob{}, false, domainotp.ErrInvalidChallengeRequest
	}

	now = now.UTC()
	lockedUntil := now.Add(leaseDuration)

	if !lockedUntil.After(now) {
		return domainotp.DeliveryJob{}, false, domainotp.ErrInvalidChallengeRequest
	}

	tx, err := r.pool.BeginTx(ctx, pgx.TxOptions{})
	if err != nil {
		return domainotp.DeliveryJob{}, false, fmt.Errorf(
			"begin OTP delivery claim: %w",
			err,
		)
	}
	defer rollbackOTPDeliveryTx(ctx, tx)

	var (
		job            domainotp.DeliveryJob
		deliveryKind   string
		expectedStatus string
		keyID          string
		nonce          []byte
		ciphertext     []byte
		leaseToken     string
	)

	err = tx.QueryRow(
		ctx,
		`
WITH candidate AS (
	SELECT id
	FROM public.auth_email_otp_deliveries
	WHERE
		(
			status = 'QUEUED'
			AND available_at <= $1
		)
		OR
		(
			status = 'PROCESSING'
			AND locked_until <= $1
		)
	ORDER BY available_at ASC, created_at ASC, id ASC
	LIMIT 1
	FOR UPDATE SKIP LOCKED
)
UPDATE public.auth_email_otp_deliveries AS d
SET
	status = 'PROCESSING',
	attempt_count = d.attempt_count + 1,
	locked_until = $2,
	lease_token = gen_random_uuid(),
	updated_at = $1
FROM candidate
WHERE d.id = candidate.id
RETURNING
	d.id::text,
	d.challenge_id::text,
	d.delivery_kind,
	d.generation,
	d.expected_status,
	d.expected_generation,
	d.expected_code_digest,
	d.code_digest,
	d.encryption_key_id,
	d.code_nonce,
	d.code_ciphertext,
	d.attempt_count,
	d.lease_token::text,
	d.locked_until
`,
		now,
		lockedUntil,
	).Scan(
		&job.ID,
		&job.ChallengeID,
		&deliveryKind,
		&job.Generation,
		&expectedStatus,
		&job.ExpectedGeneration,
		&job.ExpectedCodeDigest,
		&job.CodeDigest,
		&keyID,
		&nonce,
		&ciphertext,
		&job.AttemptCount,
		&leaseToken,
		&job.LockedUntil,
	)

	if errors.Is(err, pgx.ErrNoRows) {
		if commitErr := tx.Commit(ctx); commitErr != nil {
			return domainotp.DeliveryJob{}, false, fmt.Errorf(
				"commit empty OTP delivery claim: %w",
				commitErr,
			)
		}

		return domainotp.DeliveryJob{}, false, nil
	}

	if err != nil {
		return domainotp.DeliveryJob{}, false, mapOTPDeliveryPostgresError(
			fmt.Errorf("claim OTP delivery: %w", err),
		)
	}

	var purpose string

	err = tx.QueryRow(
		ctx,
		`
SELECT
	purpose,
	email,
	COALESCE(user_id::text, '')
FROM public.auth_email_otp_challenges
WHERE id = $1::uuid
`,
		job.ChallengeID,
	).Scan(
		&purpose,
		&job.Email,
		&job.UserID,
	)

	if errors.Is(err, pgx.ErrNoRows) {
		return domainotp.DeliveryJob{}, false, domainotp.ErrChallengeNotFound
	}

	if err != nil {
		return domainotp.DeliveryJob{}, false, mapOTPDeliveryPostgresError(
			fmt.Errorf("load OTP delivery challenge identity: %w", err),
		)
	}

	job.Kind = domainotp.DeliveryKind(deliveryKind)
	job.Purpose = domainotp.Purpose(purpose)
	job.ExpectedStatus = domainotp.Status(expectedStatus)
	job.LeaseToken = leaseToken

	job.EncryptedCode = domainotp.EncryptedCode{
		KeyID:      keyID,
		Nonce:      nonce,
		Ciphertext: ciphertext,
	}

	if err := tx.Commit(ctx); err != nil {
		return domainotp.DeliveryJob{}, false, fmt.Errorf(
			"commit OTP delivery claim: %w",
			err,
		)
	}

	return job, true, nil
}

// CompleteDelivery activates the delivered OTP.
//
// The operation validates:
//   - Delivery status.
//   - Worker lease token.
//   - Lease expiration.
//   - Delivery generation.
//   - Expected challenge status.
//   - Expected challenge generation.
//   - Expected previous digest.
//
// For INITIAL delivery, the challenge transitions:
//
//	DELIVERY_PENDING -> PENDING
//
// For RESEND delivery, the challenge transitions:
//
//	PENDING         -> PENDING
//	DELIVERY_PENDING -> PENDING
//
// Successful resend increments resend_count and code_generation exactly once.
//
// Migration 000016 clears the staged delivery payload when status becomes SENT.
func (r *OTPDeliveryRepository) CompleteDelivery(
	ctx context.Context,
	completion domainotp.DeliveryCompletion,
) error {
	if err := r.validate(); err != nil {
		return err
	}

	if completion.DeliveryID == "" ||
		completion.LeaseToken == "" ||
		completion.SentAt.IsZero() ||
		completion.ExpiresAt.IsZero() ||
		!completion.ExpiresAt.After(completion.SentAt) {
		return domainotp.ErrInvalidChallengeRequest
	}

	sentAt := completion.SentAt.UTC()
	expiresAt := completion.ExpiresAt.UTC()

	tx, challengeID, err := beginLockedOTPDeliveryTx(
		ctx,
		r.pool,
		completion.DeliveryID,
	)
	if err != nil {
		return err
	}
	defer rollbackOTPDeliveryTx(ctx, tx)

	var (
		deliveryChallengeID string
		status              string
		leaseToken          string
		lockedUntil         pgtype.Timestamptz
		leaseActive         bool
		deliveryKind        string
		generation          int64
		expectedStatus      string
		expectedGeneration  int64
		expectedCodeDigest  []byte
		codeDigest          []byte
	)

	err = tx.QueryRow(
		ctx,
		`
SELECT
	challenge_id::text,
	status,
	COALESCE(lease_token::text, ''),
	locked_until,
	COALESCE(locked_until > clock_timestamp(), FALSE),
	delivery_kind,
	generation,
	expected_status,
	expected_generation,
	expected_code_digest,
	code_digest
FROM public.auth_email_otp_deliveries
WHERE id = $1::uuid
  AND challenge_id = $2::uuid
FOR UPDATE
`,
		completion.DeliveryID,
		challengeID,
	).Scan(
		&deliveryChallengeID,
		&status,
		&leaseToken,
		&lockedUntil,
		&leaseActive,
		&deliveryKind,
		&generation,
		&expectedStatus,
		&expectedGeneration,
		&expectedCodeDigest,
		&codeDigest,
	)

	if errors.Is(err, pgx.ErrNoRows) {
		return domainotp.ErrDeliveryLeaseConflict
	}

	if err != nil {
		return mapOTPDeliveryPostgresError(
			fmt.Errorf("lock OTP delivery for completion: %w", err),
		)
	}

	if deliveryChallengeID != challengeID ||
		status != string(domainotp.DeliveryProcessing) ||
		leaseToken != completion.LeaseToken ||
		!lockedUntil.Valid ||
		!leaseActive {
		return domainotp.ErrDeliveryLeaseConflict
	}

	if len(codeDigest) != 32 {
		return domainotp.ErrChallengeConflict
	}

	var (
		challengeStatus string
		purpose string
		email string
		challengeGen int64
		challengeDigest []byte
	)
	err = tx.QueryRow(ctx, `
SELECT status, purpose, email, code_generation, code_digest
FROM public.auth_email_otp_challenges
WHERE id = $1::uuid
`, challengeID).Scan(&challengeStatus, &purpose, &email, &challengeGen, &challengeDigest)

	if errors.Is(err, pgx.ErrNoRows) {
		return domainotp.ErrChallengeNotFound
	}

	if err != nil {
		return mapOTPDeliveryPostgresError(
			fmt.Errorf("load OTP challenge for delivery completion: %w", err),
		)
	}

	switch domainotp.DeliveryKind(deliveryKind) {
	case domainotp.DeliveryInitial:
		if expectedStatus != string(domainotp.StatusDeliveryPending) ||
			expectedGeneration != 1 ||
			generation != 1 ||
			challengeStatus != string(domainotp.StatusDeliveryPending) ||
			challengeGen != 1 ||
			len(expectedCodeDigest) != 0 ||
			len(challengeDigest) != 0 {
			return domainotp.ErrChallengeConflict
		}

	case domainotp.DeliveryResend:
		if generation != expectedGeneration+1 ||
			challengeGen != expectedGeneration {
			return domainotp.ErrChallengeConflict
		}

		switch domainotp.Status(expectedStatus) {
		case domainotp.StatusPending:
			if challengeStatus != string(domainotp.StatusPending) ||
				len(expectedCodeDigest) != 32 ||
				!bytes.Equal(challengeDigest, expectedCodeDigest) {
				return domainotp.ErrChallengeConflict
			}

		case domainotp.StatusExpired:
			if challengeStatus != string(domainotp.StatusDeliveryPending) ||
				len(expectedCodeDigest) != 0 ||
				len(challengeDigest) != 0 {
				return domainotp.ErrChallengeConflict
			}

		default:
			return domainotp.ErrChallengeConflict
		}

	default:
		return domainotp.ErrChallengeConflict
	}

	var challengeUpdateTag pgconn.CommandTag

	switch domainotp.DeliveryKind(deliveryKind) {
	case domainotp.DeliveryInitial:
		challengeUpdateTag, err = tx.Exec(
			ctx,
			`
UPDATE public.auth_email_otp_challenges
SET
	status = 'PENDING',
	code_digest = $2,
	last_sent_at = $3,
	expires_at = $4,
	updated_at = $3
WHERE id = $1::uuid
  AND status = 'DELIVERY_PENDING'
  AND code_generation = 1
  AND code_digest IS NULL
`,
			challengeID,
			codeDigest,
			sentAt,
			expiresAt,
		)

	case domainotp.DeliveryResend:
		switch domainotp.Status(expectedStatus) {
		case domainotp.StatusPending:
			challengeUpdateTag, err = tx.Exec(
				ctx,
				`
UPDATE public.auth_email_otp_challenges
SET
	status = 'PENDING',
	code_digest = $2,
	resend_count = resend_count + 1,
	code_generation = code_generation + 1,
	last_sent_at = $3,
	expires_at = $4,
	updated_at = $3
WHERE id = $1::uuid
  AND status = 'PENDING'
  AND code_generation = $5
  AND code_digest = $6
`,
				challengeID,
				codeDigest,
				sentAt,
				expiresAt,
				expectedGeneration,
				expectedCodeDigest,
			)

		case domainotp.StatusExpired:
			challengeUpdateTag, err = tx.Exec(
				ctx,
				`
UPDATE public.auth_email_otp_challenges
SET
	status = 'PENDING',
	code_digest = $2,
	resend_count = resend_count + 1,
	code_generation = code_generation + 1,
	last_sent_at = $3,
	expires_at = $4,
	updated_at = $3
WHERE id = $1::uuid
  AND status = 'DELIVERY_PENDING'
  AND code_generation = $5
  AND code_digest IS NULL
`,
				challengeID,
				codeDigest,
				sentAt,
				expiresAt,
				expectedGeneration,
			)

		default:
			return domainotp.ErrChallengeConflict
		}
	}

	if err != nil {
		return mapOTPDeliveryPostgresError(err)
	}

	if challengeUpdateTag.RowsAffected() != 1 {
		return domainotp.ErrChallengeConflict
	}

	// The lease must still be valid when marking the delivery SENT.
	// If it expired during this transaction, all challenge changes roll back.
	deliveryUpdateTag, err := tx.Exec(
		ctx,
		`
UPDATE public.auth_email_otp_deliveries
SET
	status = 'SENT',
	sent_at = $3,
	failed_at = NULL,
	locked_until = NULL,
	lease_token = NULL,
	last_error_code = NULL,
	updated_at = $3
WHERE id = $1::uuid
  AND challenge_id = $4::uuid
  AND status = 'PROCESSING'
  AND lease_token::text = $2
  AND locked_until > clock_timestamp()
  AND $3 <= clock_timestamp()
`,
		completion.DeliveryID,
		completion.LeaseToken,
		sentAt,
		challengeID,
	)

	if err != nil {
		return mapOTPDeliveryPostgresError(err)
	}

	if deliveryUpdateTag.RowsAffected() != 1 {
		return domainotp.ErrDeliveryLeaseConflict
	}

	_, err = tx.Exec(ctx, `
INSERT INTO public.auth_email_otp_limits (purpose, email, last_sent_at, updated_at)
VALUES ($1, $2, $3, $3)
ON CONFLICT (purpose, email) DO UPDATE
SET last_sent_at = GREATEST(
	COALESCE(auth_email_otp_limits.last_sent_at, EXCLUDED.last_sent_at),
	EXCLUDED.last_sent_at
), updated_at = EXCLUDED.updated_at
`, purpose, email, sentAt)
	if err != nil {
		return mapOTPDeliveryPostgresError(fmt.Errorf("persist OTP resend cooldown: %w", err))
	}

	if err := tx.Commit(ctx); err != nil {
		return fmt.Errorf("commit OTP delivery completion: %w", err)
	}
	return nil
}

// RetryDelivery returns a currently leased delivery to QUEUED.
//
// The same encrypted OTP, digest, and generation are retained.
// No challenge counters are modified.
func (r *OTPDeliveryRepository) RetryDelivery(
	ctx context.Context,
	retry domainotp.DeliveryRetry,
) error {
	if err := r.validate(); err != nil {
		return err
	}

	if retry.DeliveryID == "" ||
		retry.LeaseToken == "" ||
		retry.AvailableAt.IsZero() ||
		!validOTPDeliveryReasonCode(retry.ReasonCode) {
		return domainotp.ErrInvalidChallengeRequest
	}

	tx, challengeID, err := beginLockedOTPDeliveryTx(
		ctx,
		r.pool,
		retry.DeliveryID,
	)
	if err != nil {
		return err
	}
	defer rollbackOTPDeliveryTx(ctx, tx)

	tag, err := tx.Exec(
		ctx,
		`
UPDATE public.auth_email_otp_deliveries
SET
	status = 'QUEUED',
	available_at = $3,
	locked_until = NULL,
	lease_token = NULL,
	sent_at = NULL,
	failed_at = NULL,
	last_error_code = NULLIF($4, ''),
	updated_at = clock_timestamp()
WHERE id = $1::uuid
  AND challenge_id = $5::uuid
  AND status = 'PROCESSING'
  AND lease_token::text = $2
  AND locked_until > clock_timestamp()
`,
		retry.DeliveryID,
		retry.LeaseToken,
		retry.AvailableAt.UTC(),
		retry.ReasonCode,
		challengeID,
	)

	if err != nil {
		return mapOTPDeliveryPostgresError(
			fmt.Errorf("schedule OTP delivery retry: %w", err),
		)
	}

	if tag.RowsAffected() != 1 {
		return domainotp.ErrDeliveryLeaseConflict
	}

	if err := tx.Commit(ctx); err != nil {
		return fmt.Errorf("commit OTP delivery retry scheduling: %w", err)
	}

	return nil
}

// FailDelivery marks a currently leased delivery as FAILED.
//
// The encrypted OTP and staged digest are retained because the user
// may explicitly request a retry through RequeueFailedDelivery.
func (r *OTPDeliveryRepository) FailDelivery(
	ctx context.Context,
	failure domainotp.DeliveryFailure,
) error {
	if err := r.validate(); err != nil {
		return err
	}

	if failure.DeliveryID == "" ||
		failure.LeaseToken == "" ||
		failure.FailedAt.IsZero() ||
		!validOTPDeliveryReasonCode(failure.ReasonCode) {
		return domainotp.ErrInvalidChallengeRequest
	}

	tx, challengeID, err := beginLockedOTPDeliveryTx(
		ctx,
		r.pool,
		failure.DeliveryID,
	)
	if err != nil {
		return err
	}
	defer rollbackOTPDeliveryTx(ctx, tx)

	tag, err := tx.Exec(
		ctx,
		`
UPDATE public.auth_email_otp_deliveries
SET
	status = 'FAILED',
	sent_at = NULL,
	failed_at = $3,
	locked_until = NULL,
	lease_token = NULL,
	last_error_code = NULLIF($4, ''),
	updated_at = $3
WHERE id = $1::uuid
  AND challenge_id = $5::uuid
  AND status = 'PROCESSING'
  AND lease_token::text = $2
  AND locked_until > clock_timestamp()
`,
		failure.DeliveryID,
		failure.LeaseToken,
		failure.FailedAt.UTC(),
		failure.ReasonCode,
		challengeID,
	)

	if err != nil {
		return mapOTPDeliveryPostgresError(
			fmt.Errorf("mark OTP delivery failed: %w", err),
		)
	}

	if tag.RowsAffected() != 1 {
		return domainotp.ErrDeliveryLeaseConflict
	}

	if err := tx.Commit(ctx); err != nil {
		return fmt.Errorf("commit OTP delivery failure: %w", err)
	}

	return nil
}

func (r *OTPDeliveryRepository) validate() error {
	if r == nil || r.pool == nil {
		return errors.New("OTP delivery repository database pool is nil")
	}

	return nil
}

// beginLockedOTPDeliveryTx resolves the challenge before beginning the
// mutation transaction, then locks the challenge row.
//
// Lock order is always:
//
//	challenge -> delivery
//
// OTP challenge mutations use the same order. This prevents the delivery
// repository from acquiring a delivery lock first and creating a
// challenge/delivery lock inversion.
func beginLockedOTPDeliveryTx(
	ctx context.Context,
	pool *pgxpool.Pool,
	deliveryID string,
) (pgx.Tx, string, error) {
	if pool == nil {
		return nil, "", errors.New("OTP delivery database pool is nil")
	}

	if deliveryID == "" {
		return nil, "", domainotp.ErrInvalidChallengeRequest
	}

	var challengeID string

	err := pool.QueryRow(
		ctx,
		`
SELECT challenge_id::text
FROM public.auth_email_otp_deliveries
WHERE id = $1::uuid
`,
		deliveryID,
	).Scan(&challengeID)

	if errors.Is(err, pgx.ErrNoRows) {
		return nil, "", domainotp.ErrDeliveryLeaseConflict
	}

	if err != nil {
		return nil, "", mapOTPDeliveryPostgresError(
			fmt.Errorf("resolve OTP delivery challenge: %w", err),
		)
	}

	tx, err := pool.BeginTx(ctx, pgx.TxOptions{})
	if err != nil {
		return nil, "", fmt.Errorf("begin OTP delivery mutation: %w", err)
	}

	var lockedChallengeID string

	err = tx.QueryRow(
		ctx,
		`
SELECT id::text
FROM public.auth_email_otp_challenges
WHERE id = $1::uuid
FOR UPDATE
`,
		challengeID,
	).Scan(&lockedChallengeID)

	if errors.Is(err, pgx.ErrNoRows) {
		rollbackOTPDeliveryTx(ctx, tx)
		return nil, "", domainotp.ErrChallengeNotFound
	}

	if err != nil {
		rollbackOTPDeliveryTx(ctx, tx)
		return nil, "", mapOTPDeliveryPostgresError(
			fmt.Errorf("lock OTP challenge for delivery mutation: %w", err),
		)
	}

	return tx, lockedChallengeID, nil
}

func rollbackOTPDeliveryTx(ctx context.Context, tx pgx.Tx) {
	if tx == nil {
		return
	}

	_ = tx.Rollback(context.WithoutCancel(ctx))
}

func validOTPDeliveryReasonCode(value string) bool {
	if value == "" {
		return true
	}

	if len(value) > 64 {
		return false
	}

	for _, char := range value {
		if (char >= 'A' && char <= 'Z') ||
			(char >= '0' && char <= '9') ||
			char == '_' {
			continue
		}

		return false
	}

	return true
}

func mapOTPDeliveryPostgresError(err error) error {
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
		case "auth_email_otp_delivery_active_uq":
			return domainotp.ErrDeliveryAlreadyPending

		case "auth_email_otp_delivery_challenge_generation_uq":
			return domainotp.ErrChallengeConflict

		default:
			return domainotp.ErrChallengeConflict
		}

	case "23503":
		return domainotp.ErrChallengeNotFound

	case "23514":
		return domainotp.ErrChallengeConflict

	case "22P02":
		return domainotp.ErrInvalidChallengeRequest
	}

	return fmt.Errorf("OTP delivery persistence error: %w", err)
}
