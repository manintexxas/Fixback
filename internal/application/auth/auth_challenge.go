package auth

import (
	"context"
	"crypto/rand"
	"encoding/hex"
	"errors"
	"log/slog"
	"time"

	"FB/internal/domain/identity"
	domainotp "FB/internal/domain/otp"
)

type OTPChallengeRepository interface {
	// FindLatestByIdentity returns the latest reusable challenge.
	//
	// REGISTRATION:
	//   purpose + email + user_id IS NULL
	//
	// ACCOUNT_RECOVERY:
	//   purpose + email + server-resolved user_id
	//
	// LOCKED and EXPIRED challenges must remain discoverable.
	// CONSUMED and SUPERSEDED challenges must not be returned.
	//
	// The latest delivery state must also be populated.
	FindLatestByIdentity(
		ctx context.Context,
		purpose domainotp.Purpose,
		email string,
		userID string,
	) (domainotp.Challenge, bool, error)

	FindByID(
		ctx context.Context,
		challengeID string,
	) (domainotp.Challenge, error)

	FindIdentityLimits(
		ctx context.Context,
		purpose domainotp.Purpose,
		email string,
	) (OTPIdentityLimits, error)

	// Creates the challenge and initial outbox row in one transaction.
	//
	// Challenge:
	//   status = DELIVERY_PENDING
	//   code_digest = NULL
	//   last_sent_at = NULL
	//   expires_at = NULL
	//
	// Delivery:
	//   kind = INITIAL
	//   status = QUEUED
	//   generation = 1
	CreateWithInitialDelivery(
		ctx context.Context,
		challenge domainotp.Challenge,
		delivery domainotp.Delivery,
		resendLimit *OTPResendLimitCommand,
	) error

	// Creates a resend outbox row atomically with challenge validation.
	//
	// PENDING:
	//   Keep the currently delivered OTP active.
	//
	// EXPIRED:
	//   Transition EXPIRED -> DELIVERY_PENDING in the same transaction.
	//
	// The repository must validate cooldown, resend limit, attempt limit,
	// generation, expected digest, and active delivery uniqueness.
	//
	// Challenge resend_count and code_generation are NOT incremented here.
	// They are incremented only by successful delivery completion.
	QueueResend(
		ctx context.Context,
		command OTPResendCommand,
	) error

	// Marks an expired PENDING challenge as EXPIRED and clears its digest.
	//
	// Must reject or conflict when a QUEUED/PROCESSING delivery exists.
	MarkExpired(
		ctx context.Context,
		challengeID string,
		expectedGeneration int64,
		now time.Time,
	) error

	// Atomically increments attempt_count.
	//
	// When the resulting count reaches maxAttempts:
	//   status = LOCKED
	//   code_digest = NULL
	//
	// expectedGeneration and expectedDigest prevent stale verification
	// attempts from modifying a newer OTP generation.
	RecordFailedAttempt(
		ctx context.Context,
		challengeID string,
		expectedGeneration int64,
		expectedDigest []byte,
		maxAttempts int,
		verificationWindow time.Duration,
		verificationLockCooldown time.Duration,
		now time.Time,
	) (locked bool, err error)

	// Atomically changes PENDING to VERIFIED and clears code_digest.
	//
	// Must compare generation, digest, and expiry.
	// It must cancel queued/processing outbox work in the same transaction.
	MarkVerified(
		ctx context.Context,
		challengeID string,
		expectedGeneration int64,
		expectedDigest []byte,
		now time.Time,
	) error

	// Requeues the latest FAILED delivery for an explicit user action.
	//
	// Reuses the exact same encrypted OTP, digest, and generation.
	// Must NOT increment challenge resend_count or code_generation.
	//
	// If the active OTP expired while the delivery was failing, the
	// repository must prepare the challenge for delivery atomically.
	//
	// retryCooldown is measured from the delivery's failed_at timestamp.
	RequeueFailedDelivery(
		ctx context.Context,
		challengeID string,
		expectedDeliveryGeneration int64,
		retryCooldown time.Duration,
		now time.Time,
	) error
}

type OTPResendCommand struct {
	ChallengeID string

	ExpectedStatus     domainotp.Status
	ExpectedGeneration int64
	ExpectedDigest     []byte

	Delivery domainotp.Delivery

	RequestedAt    time.Time
	ResendCooldown time.Duration
	MaxResends     int
	MaxAttempts    int
	ResendWindow   time.Duration
}

type OTPResendLimitCommand struct {
	RequestedAt    time.Time
	ResendCooldown time.Duration
	MaxResends     int
	Window         time.Duration
}

type OTPIdentityLimits struct {
	ResendCount              int
	ResendWindowStartedAt    time.Time
	LastSentAt               time.Time
	VerificationBlockedUntil time.Time
	VerificationFailCount int
	VerificationWindowStartedAt time.Time
}

type OTPCodeManager interface {
	Generate() (string, error)
	Digest(challenge domainotp.Challenge, code string) ([]byte, error)
	Matches(challenge domainotp.Challenge, code string) bool
}

// Implemented by the platform security adapter.
//
// Encryption key must be independent from the OTP HMAC key.
type OTPDeliveryProtector interface {
	Encrypt(
		challenge domainotp.Challenge,
		generation int64,
		code string,
	) (domainotp.EncryptedCode, error)
}

// Worker-side persistence contract.
//
// CompleteDelivery must atomically:
//  1. Validate delivery ID and worker lease.
//  2. Validate challenge state and expected generation.
//  3. Activate the delivered digest.
//  4. Increment resend_count/code_generation for a successful resend.
//  5. Set last_sent_at and expires_at.
//  6. Mark delivery SENT.
//  7. Clear staged digest and encrypted OTP payload from the outbox row.
type OTPDeliveryWorkerRepository interface {
	IsDeliveryClaimActive(ctx context.Context, deliveryID, leaseToken string) (bool, error)

	ClaimNextDelivery(
		ctx context.Context,
		now time.Time,
		leaseDuration time.Duration,
	) (domainotp.DeliveryJob, bool, error)

	CompleteDelivery(
		ctx context.Context,
		completion domainotp.DeliveryCompletion,
	) error

	RetryDelivery(
		ctx context.Context,
		retry domainotp.DeliveryRetry,
	) error

	FailDelivery(
		ctx context.Context,
		failure domainotp.DeliveryFailure,
	) error
}

type OTPEmailSender interface {
	// Return nil only after the SMTP server accepts the message.
	SendOTP(
		ctx context.Context,
		email string,
		purpose domainotp.Purpose,
		code string,
	) error
}

type OTPChallengeConfig struct {
	CodeTTL                  time.Duration
	MaxAttempts              int
	ResendCooldown           time.Duration
	MaxResends               int
	DeliveryRetryCooldown    time.Duration
	VerificationLockCooldown time.Duration
}

func (c OTPChallengeConfig) Validate() error {
	if c.CodeTTL <= 0 {
		return errors.New("OTP code TTL must be greater than zero")
	}

	if c.MaxAttempts <= 0 {
		return errors.New("OTP maximum attempts must be greater than zero")
	}

	if c.ResendCooldown <= 0 {
		return errors.New("OTP resend cooldown must be greater than zero")
	}

	if c.MaxResends < 0 {
		return errors.New("OTP maximum resends cannot be negative")
	}

	if c.DeliveryRetryCooldown <= 0 {
		return errors.New("OTP delivery retry cooldown must be greater than zero")
	}

	if c.VerificationLockCooldown <= 0 {
		return errors.New("OTP verification lock cooldown must be greater than zero")
	}

	return nil
}

type OTPChallengeIdentity struct {
	Purpose domainotp.Purpose
	Email   string

	// ACCOUNT_RECOVERY:
	// This value must come from backend account resolution.
	// Never trust a user ID supplied directly by the client.
	UserID string
}

type OTPChallengeState struct {
	ChallengeID string            `json:"challenge_id"`
	Purpose     domainotp.Purpose `json:"purpose"`
	Status      domainotp.Status  `json:"status"`

	DeliveryPending bool                     `json:"delivery_pending"`
	DeliveryKind    domainotp.DeliveryKind   `json:"delivery_kind,omitempty"`
	DeliveryStatus  domainotp.DeliveryStatus `json:"delivery_status,omitempty"`

	CountdownStarted  bool       `json:"countdown_started"`
	ServerNow         time.Time  `json:"server_now"`
	LastSentAt        *time.Time `json:"last_sent_at,omitempty"`
	ExpiresAt         *time.Time `json:"expires_at,omitempty"`
	ResendAvailableAt             *time.Time `json:"resend_available_at,omitempty"`
	ResendRateLimitAvailableAt    *time.Time `json:"resend_rate_limit_available_at,omitempty"`
	RetryAvailableAt              *time.Time `json:"retry_available_at,omitempty"`
	VerificationRetryAvailableAt  *time.Time `json:"verification_retry_available_at,omitempty"`

	AttemptsRemaining int `json:"attempts_remaining"`
	ResendsRemaining  int `json:"resends_remaining"`
	ResendCooldownSeconds int `json:"resend_cooldown_seconds"`
}

type OTPChallengeService struct {
	repository OTPChallengeRepository
	codes      OTPCodeManager
	protector  OTPDeliveryProtector
	config     OTPChallengeConfig
	logger     *slog.Logger
	now        func() time.Time
}

func NewOTPChallengeService(
	repository OTPChallengeRepository,
	codes OTPCodeManager,
	protector OTPDeliveryProtector,
	config OTPChallengeConfig,
	logger *slog.Logger,
) (*OTPChallengeService, error) {
	if repository == nil {
		return nil, errors.New("OTP challenge repository is required")
	}

	if codes == nil {
		return nil, errors.New("OTP code manager is required")
	}

	if protector == nil {
		return nil, errors.New("OTP delivery protector is required")
	}

	if config.VerificationLockCooldown <= 0 {
		config.VerificationLockCooldown = 60 * time.Second
	}

	if err := config.Validate(); err != nil {
		return nil, err
	}

	if logger == nil {
		logger = slog.Default()
	}

	return &OTPChallengeService{
		repository: repository,
		codes:      codes,
		protector:  protector,
		config:     config,
		logger:     logger,
		now:        time.Now,
	}, nil
}

// StartOrResume either returns an existing reusable challenge or creates
// exactly one initial challenge and outbox delivery.
//
// Re-entering the OTP menu does not generate another code and does not
// enqueue another email.
func (s *OTPChallengeService) StartOrResume(
	ctx context.Context,
	request OTPChallengeIdentity,
) (OTPChallengeState, error) {
	if err := ctx.Err(); err != nil {
		return OTPChallengeState{}, err
	}
	if err := validateOTPIdentity(request); err != nil {
		return OTPChallengeState{}, err
	}

	existing, found, err := s.repository.FindLatestByIdentity(
		ctx, request.Purpose, request.Email, request.UserID,
	)
	if err != nil {
		return OTPChallengeState{}, s.repositoryError(ctx, "auth.otp.resume_failed", request.Purpose, err)
	}
	now := s.now().UTC()

	if found {
		if existing.Status == domainotp.StatusLocked {
			limits, limitErr := s.repository.FindIdentityLimits(ctx, request.Purpose, request.Email)
			if limitErr != nil {
				return OTPChallengeState{}, s.repositoryError(ctx, "auth.otp.resume_limit_load_failed", request.Purpose, limitErr)
			}
			lockDeadline := existing.UpdatedAt.Add(s.config.VerificationLockCooldown)
			if now.Before(lockDeadline) {
				return s.stateOf(existing, limits), nil
			}
			if deadline := s.resendRateLimitDeadline(limits, now); !deadline.IsZero() {
				return s.stateOf(existing, limits), domainotp.NewResendRateLimitedError(deadline.Sub(now))
			}
			lastSentAt := limits.LastSentAt
			if lastSentAt.IsZero() {
				lastSentAt = existing.LastSentAt
			}
			if !lastSentAt.IsZero() && now.Before(lastSentAt.Add(s.config.ResendCooldown)) {
				return s.stateOf(existing, limits), nil
			}
			return s.createChallenge(ctx, request, now, &OTPResendLimitCommand{
				RequestedAt: now,
				ResendCooldown: s.config.ResendCooldown,
				MaxResends: s.config.MaxResends,
				Window: s.config.CodeTTL,
			})
		}

		if request.Purpose != domainotp.PurposeAccountRecovery || existing.Status != domainotp.StatusVerified {
			return s.stateFor(ctx, existing)
		}
	}

	return s.createChallenge(ctx, request, now, nil)
}

func (s *OTPChallengeService) createChallenge(
	ctx context.Context,
	request OTPChallengeIdentity,
	now time.Time,
	resendLimit *OTPResendLimitCommand,
) (OTPChallengeState, error) {
	challengeID, err := newOTPChallengeID()
	if err != nil {
		return OTPChallengeState{}, s.unavailable(
			ctx,
			"auth.otp.issue_failed",
			"OTP_ID_GENERATION_FAILED",
			request.Purpose,
		)
	}

	deliveryID, err := newOTPChallengeID()
	if err != nil {
		return OTPChallengeState{}, s.unavailable(
			ctx,
			"auth.otp.issue_failed",
			"OTP_DELIVERY_ID_GENERATION_FAILED",
			request.Purpose,
		)
	}

	challenge := domainotp.Challenge{
		ID:             challengeID,
		Purpose:        request.Purpose,
		Email:          request.Email,
		UserID:         request.UserID,
		Status:         domainotp.StatusDeliveryPending,
		AttemptCount:   0,
		ResendCount:    0,
		CodeGeneration: 1,
		CreatedAt:      now,
		UpdatedAt:      now,

		// last_sent_at and expires_at remain zero until SMTP accepts
		// the first OTP email.
	}

	code, err := s.codes.Generate()
	if err != nil {
		return OTPChallengeState{}, s.unavailable(
			ctx,
			"auth.otp.issue_failed",
			"OTP_GENERATION_FAILED",
			request.Purpose,
		)
	}

	digest, err := s.codes.Digest(challenge, code)
	if err != nil {
		return OTPChallengeState{}, s.unavailable(
			ctx,
			"auth.otp.issue_failed",
			"OTP_DIGEST_GENERATION_FAILED",
			request.Purpose,
		)
	}

	encrypted, err := s.protector.Encrypt(
		challenge,
		challenge.CodeGeneration,
		code,
	)
	if err != nil {
		return OTPChallengeState{}, s.unavailable(
			ctx,
			"auth.otp.issue_failed",
			"OTP_ENCRYPTION_FAILED",
			request.Purpose,
		)
	}

	delivery := domainotp.Delivery{
		ID:                 deliveryID,
		ChallengeID:        challenge.ID,
		Kind:               domainotp.DeliveryInitial,
		Status:             domainotp.DeliveryQueued,
		Generation:         1,
		ExpectedStatus:     domainotp.StatusDeliveryPending,
		ExpectedGeneration: 1,
		CodeDigest:         digest,
		EncryptedCode:      encrypted,
		AvailableAt:        now,
		CreatedAt:          now,
		UpdatedAt:          now,
	}

	if err := s.repository.CreateWithInitialDelivery(
		ctx,
		challenge,
		delivery,
		resendLimit,
	); err != nil {
		if errors.Is(err, domainotp.ErrChallengeAlreadyActive) {
			// A concurrent request created the challenge first.
			return s.GetState(ctx, request)
		}

		return OTPChallengeState{}, s.repositoryError(
			ctx,
			"auth.otp.issue_failed",
			request.Purpose,
			err,
		)
	}

	challenge.LatestDeliveryKind = domainotp.DeliveryInitial
	challenge.LatestDeliveryStatus = domainotp.DeliveryQueued
	challenge.LatestDeliveryGeneration = 1

	s.logger.InfoContext(
		ctx,
		"auth.otp.delivery_queued",
		"challenge_id", challenge.ID,
		"purpose", challenge.Purpose,
		"delivery_kind", domainotp.DeliveryInitial,
	)

	return s.stateFor(ctx, challenge)
}
// GetState is used when the user reopens the OTP screen.
// It is read-only and must never generate or send an OTP.
func (s *OTPChallengeService) GetState(
	ctx context.Context,
	request OTPChallengeIdentity,
) (OTPChallengeState, error) {
	if err := ctx.Err(); err != nil {
		return OTPChallengeState{}, err
	}

	if err := validateOTPIdentity(request); err != nil {
		return OTPChallengeState{}, err
	}

	challenge, found, err := s.repository.FindLatestByIdentity(
		ctx,
		request.Purpose,
		request.Email,
		request.UserID,
	)
	if err != nil {
		return OTPChallengeState{}, s.repositoryError(
			ctx,
			"auth.otp.state_load_failed",
			request.Purpose,
			err,
		)
	}

	if !found {
		return OTPChallengeState{}, domainotp.ErrChallengeNotFound
	}

	return s.stateFor(ctx, challenge)
}

// RequestResend is called only after an explicit user action.
//
// If the latest delivery failed, the existing encrypted payload is
// requeued. No new OTP or generation is created.
//
// Otherwise, a new OTP generation is staged in the outbox. The currently
// delivered OTP remains active until successful delivery completion.
func (s *OTPChallengeService) RequestResend(
	ctx context.Context,
	request OTPChallengeIdentity,
) (OTPChallengeState, error) {
	if err := ctx.Err(); err != nil {
		return OTPChallengeState{}, err
	}
	if err := validateOTPIdentity(request); err != nil {
		return OTPChallengeState{}, err
	}

	challenge, found, err := s.repository.FindLatestByIdentity(
		ctx, request.Purpose, request.Email, request.UserID,
	)
	if err != nil {
		return OTPChallengeState{}, s.repositoryError(ctx, "auth.otp.resend_load_failed", request.Purpose, err)
	}
	if !found {
		return OTPChallengeState{}, domainotp.ErrChallengeNotFound
	}

	now := s.now().UTC()
	limits, err := s.repository.FindIdentityLimits(ctx, request.Purpose, request.Email)
	if err != nil {
		return OTPChallengeState{}, s.repositoryError(ctx, "auth.otp.resend_limit_load_failed", request.Purpose, err)
	}

	// A failed SMTP delivery retries the same staged code and does not use
	// another resend slot, so this path remains available independently.
	if challenge.LatestDeliveryStatus == domainotp.DeliveryFailed {
		switch challenge.Status {
		case domainotp.StatusDeliveryPending, domainotp.StatusPending, domainotp.StatusExpired:
		default:
			return OTPChallengeState{}, domainotp.ErrChallengeNotPending
		}
		if err := s.repository.RequeueFailedDelivery(
			ctx, challenge.ID, challenge.LatestDeliveryGeneration,
			s.config.DeliveryRetryCooldown, now,
		); err != nil {
			if errors.Is(err, domainotp.ErrDeliveryAlreadyPending) ||
				errors.Is(err, domainotp.ErrDeliveryRetryCooldown) ||
				errors.Is(err, domainotp.ErrChallengeConflict) {
				return s.stateFor(ctx, challenge)
			}
			return OTPChallengeState{}, s.repositoryError(ctx, "auth.otp.delivery_retry_failed", request.Purpose, err)
		}
		updated, findErr := s.repository.FindByID(ctx, challenge.ID)
		if findErr != nil {
			return OTPChallengeState{}, s.repositoryError(ctx, "auth.otp.delivery_retry_reload_failed", request.Purpose, findErr)
		}
		return s.stateFor(ctx, updated)
	}

	if deadline := s.resendRateLimitDeadline(limits, now); !deadline.IsZero() {
		return s.stateOf(challenge, limits), domainotp.NewResendRateLimitedError(deadline.Sub(now))
	}
	if challenge.LatestDeliveryStatus.Active() {
		return s.stateOf(challenge, limits), nil
	}

	lastSentAt := limits.LastSentAt
	if lastSentAt.IsZero() {
		lastSentAt = challenge.LastSentAt
	}
	if !lastSentAt.IsZero() && now.Before(lastSentAt.Add(s.config.ResendCooldown)) {
		return s.stateOf(challenge, limits), nil
	}

	// A verification-locked challenge has no valid digest. Resend creates a
	// replacement challenge but does not clear the identity verification lock.
	if challenge.Status == domainotp.StatusLocked {
		return s.createChallenge(ctx, request, now, &OTPResendLimitCommand{
			RequestedAt: now,
			ResendCooldown: s.config.ResendCooldown,
			MaxResends: s.config.MaxResends,
			Window: s.config.CodeTTL,
		})
	}

	if challenge.Status == domainotp.StatusPending {
		if challenge.ExpiresAt.IsZero() {
			return OTPChallengeState{}, domainotp.ErrChallengeUnavailable
		}
		if !now.Before(challenge.ExpiresAt) {
			if err := s.repository.MarkExpired(ctx, challenge.ID, challenge.CodeGeneration, now); err != nil {
				if errors.Is(err, domainotp.ErrDeliveryAlreadyPending) ||
					errors.Is(err, domainotp.ErrChallengeConflict) {
					return s.stateFor(ctx, challenge)
				}
				return OTPChallengeState{}, s.repositoryError(ctx, "auth.otp.resend_expire_failed", request.Purpose, err)
			}
			challenge, err = s.repository.FindByID(ctx, challenge.ID)
			if err != nil {
				return OTPChallengeState{}, s.repositoryError(ctx, "auth.otp.resend_reload_failed", request.Purpose, err)
			}
			if challenge.LatestDeliveryStatus.Active() {
				return s.stateFor(ctx, challenge)
			}
		}
	}

	switch challenge.Status {
	case domainotp.StatusPending, domainotp.StatusExpired:
	case domainotp.StatusDeliveryPending:
		return s.stateFor(ctx, challenge)
	case domainotp.StatusLocked:
		return s.createChallenge(ctx, request, now, &OTPResendLimitCommand{
			RequestedAt: now,
			ResendCooldown: s.config.ResendCooldown,
			MaxResends: s.config.MaxResends,
			Window: s.config.CodeTTL,
		})
	case domainotp.StatusVerified, domainotp.StatusConsumed:
		return OTPChallengeState{}, domainotp.ErrChallengeNotPending
	case domainotp.StatusSuperseded:
		return OTPChallengeState{}, domainotp.ErrChallengeSuperseded
	default:
		return OTPChallengeState{}, domainotp.ErrChallengeNotPending
	}

	if challenge.AttemptCount >= s.config.MaxAttempts {
		return OTPChallengeState{}, domainotp.ErrChallengeLocked
	}
	if challenge.CodeGeneration <= 0 || challenge.CodeGeneration >= int64(1<<63-1) {
		return OTPChallengeState{}, domainotp.ErrChallengeUnavailable
	}

	nextGeneration := challenge.CodeGeneration + 1
	deliveryID, err := newOTPChallengeID()
	if err != nil {
		return OTPChallengeState{}, s.unavailable(ctx, "auth.otp.resend_failed", "OTP_DELIVERY_ID_GENERATION_FAILED", request.Purpose)
	}
	code, err := s.codes.Generate()
	if err != nil {
		return OTPChallengeState{}, s.unavailable(ctx, "auth.otp.resend_failed", "OTP_GENERATION_FAILED", request.Purpose)
	}
	nextChallenge := challenge
	nextChallenge.CodeGeneration = nextGeneration
	digest, err := s.codes.Digest(nextChallenge, code)
	if err != nil {
		return OTPChallengeState{}, s.unavailable(ctx, "auth.otp.resend_failed", "OTP_DIGEST_GENERATION_FAILED", request.Purpose)
	}
	encrypted, err := s.protector.Encrypt(nextChallenge, nextGeneration, code)
	if err != nil {
		return OTPChallengeState{}, s.unavailable(ctx, "auth.otp.resend_failed", "OTP_ENCRYPTION_FAILED", request.Purpose)
	}

	delivery := domainotp.Delivery{
		ID: deliveryID,
		ChallengeID: challenge.ID,
		Kind: domainotp.DeliveryResend,
		Status: domainotp.DeliveryQueued,
		Generation: nextGeneration,
		ExpectedStatus: challenge.Status,
		ExpectedGeneration: challenge.CodeGeneration,
		ExpectedCodeDigest: append([]byte(nil), challenge.CodeDigest...),
		CodeDigest: digest,
		EncryptedCode: encrypted,
		AvailableAt: now,
		CreatedAt: now,
		UpdatedAt: now,
	}
	command := OTPResendCommand{
		ChallengeID: challenge.ID,
		ExpectedStatus: challenge.Status,
		ExpectedGeneration: challenge.CodeGeneration,
		ExpectedDigest: append([]byte(nil), challenge.CodeDigest...),
		Delivery: delivery,
		RequestedAt: now,
		ResendCooldown: s.config.ResendCooldown,
		MaxResends: s.config.MaxResends,
		MaxAttempts: s.config.MaxAttempts,
		ResendWindow: s.config.CodeTTL,
	}
	if err := s.repository.QueueResend(ctx, command); err != nil {
		if errors.Is(err, domainotp.ErrDeliveryAlreadyPending) ||
			errors.Is(err, domainotp.ErrChallengeConflict) ||
			errors.Is(err, domainotp.ErrResendCooldown) {
			return s.stateFor(ctx, challenge)
		}
		return OTPChallengeState{}, s.repositoryError(ctx, "auth.otp.resend_queue_failed", request.Purpose, err)
	}
	updated, err := s.repository.FindByID(ctx, challenge.ID)
	if err != nil {
		return OTPChallengeState{}, s.repositoryError(ctx, "auth.otp.resend_reload_failed", request.Purpose, err)
	}
	s.logger.InfoContext(ctx, "auth.otp.resend_queued",
		"challenge_id", challenge.ID,
		"purpose", challenge.Purpose,
		"generation", nextGeneration,
	)
	return s.stateFor(ctx, updated)
}

// Verify accepts only an OTP generation that was successfully delivered.
//
// If a resend is queued or processing, the previous delivered OTP remains
// valid until the new delivery is atomically activated.
func (s *OTPChallengeService) Verify(
	ctx context.Context,
	challengeID string,
	purpose domainotp.Purpose,
	submittedCode string,
) (domainotp.VerifiedChallenge, error) {
	if err := ctx.Err(); err != nil {
		return domainotp.VerifiedChallenge{}, err
	}

	if !validUUID(challengeID) || !purpose.Valid() {
		return domainotp.VerifiedChallenge{}, domainotp.ErrChallengeNotFound
	}
	if !validOTPCodeFormat(submittedCode) {
		return domainotp.VerifiedChallenge{}, domainotp.ErrInvalidOTPCode
	}

	challenge, err := s.repository.FindByID(ctx, challengeID)
	if err != nil {
		return domainotp.VerifiedChallenge{}, s.repositoryError(
			ctx,
			"auth.otp.verify_load_failed",
			purpose,
			err,
		)
	}

	if challenge.Purpose != purpose {
		return domainotp.VerifiedChallenge{}, domainotp.ErrChallengeNotFound
	}

	now := s.now().UTC()
	limits, err := s.repository.FindIdentityLimits(ctx, challenge.Purpose, challenge.Email)
	if err != nil {
		return domainotp.VerifiedChallenge{}, s.repositoryError(ctx, "auth.otp.verify_limit_load_failed", purpose, err)
	}
	if limits.VerificationBlockedUntil.After(now) {
		return domainotp.VerifiedChallenge{}, domainotp.NewChallengeLockedError(limits.VerificationBlockedUntil.Sub(now))
	}

	switch challenge.Status {
	case domainotp.StatusDeliveryPending:
		return domainotp.VerifiedChallenge{}, domainotp.ErrChallengeDeliveryPending

	case domainotp.StatusLocked:
		retryAt := challenge.UpdatedAt.Add(s.config.VerificationLockCooldown)
		return domainotp.VerifiedChallenge{}, domainotp.NewChallengeLockedError(retryAt.Sub(s.now().UTC()))

	case domainotp.StatusExpired:
		return domainotp.VerifiedChallenge{}, domainotp.ErrChallengeExpired

	case domainotp.StatusPending:
		// Continue.

	case domainotp.StatusVerified,
		domainotp.StatusConsumed:
		return domainotp.VerifiedChallenge{}, domainotp.ErrChallengeNotPending

	case domainotp.StatusSuperseded:
		return domainotp.VerifiedChallenge{}, domainotp.ErrChallengeSuperseded

	default:
		return domainotp.VerifiedChallenge{}, domainotp.ErrChallengeNotPending
	}

	if challenge.AttemptCount >= s.config.MaxAttempts {
		return domainotp.VerifiedChallenge{}, domainotp.ErrChallengeLocked
	}

	if len(challenge.CodeDigest) != 32 ||
		challenge.ExpiresAt.IsZero() ||
		challenge.LastSentAt.IsZero() {
		return domainotp.VerifiedChallenge{}, domainotp.ErrChallengeUnavailable
	}

	if !now.Before(challenge.ExpiresAt) {
		if err := s.repository.MarkExpired(
			ctx,
			challenge.ID,
			challenge.CodeGeneration,
			now,
		); err != nil {
			if errors.Is(err, domainotp.ErrDeliveryAlreadyPending) {
				return domainotp.VerifiedChallenge{}, domainotp.ErrChallengeExpired
			}

			return domainotp.VerifiedChallenge{}, s.repositoryError(
				ctx,
				"auth.otp.verify_expire_failed",
				purpose,
				err,
			)
		}

		return domainotp.VerifiedChallenge{}, domainotp.ErrChallengeExpired
	}

	if !s.codes.Matches(challenge, submittedCode) {
		locked, err := s.repository.RecordFailedAttempt(
			ctx,
			challenge.ID,
			challenge.CodeGeneration,
			challenge.CodeDigest,
			s.config.MaxAttempts,
			s.config.CodeTTL,
			s.config.VerificationLockCooldown,
			now,
		)
		if err != nil {
			return domainotp.VerifiedChallenge{}, s.repositoryError(
				ctx,
				"auth.otp.attempt_update_failed",
				purpose,
				err,
			)
		}

		if locked {
			s.logger.WarnContext(
				ctx,
				"auth.otp.locked",
				"challenge_id", challenge.ID,
				"purpose", challenge.Purpose,
				"reason_code", "OTP_MAX_ATTEMPTS_REACHED",
			)

			return domainotp.VerifiedChallenge{}, domainotp.NewChallengeLockedError(
				s.config.VerificationLockCooldown,
			)
		}

		s.logger.WarnContext(
			ctx,
			"auth.otp.verify_rejected",
			"challenge_id", challenge.ID,
			"purpose", challenge.Purpose,
			"reason_code", "OTP_CODE_MISMATCH",
		)

		return domainotp.VerifiedChallenge{}, domainotp.ErrInvalidOTPCode
	}

	if err := s.repository.MarkVerified(
		ctx,
		challenge.ID,
		challenge.CodeGeneration,
		challenge.CodeDigest,
		now,
	); err != nil {
		return domainotp.VerifiedChallenge{}, s.repositoryError(
			ctx,
			"auth.otp.verify_commit_failed",
			purpose,
			err,
		)
	}

	s.logger.InfoContext(
		ctx,
		"auth.otp.verified",
		"challenge_id", challenge.ID,
		"purpose", challenge.Purpose,
	)

	return domainotp.VerifiedChallenge{
		ID:         challenge.ID,
		Purpose:    challenge.Purpose,
		Email:      challenge.Email,
		UserID:     challenge.UserID,
		VerifiedAt: now,
	}, nil
}

func (s *OTPChallengeService) stateFor(
	ctx context.Context,
	challenge domainotp.Challenge,
) (OTPChallengeState, error) {
	limits, err := s.repository.FindIdentityLimits(ctx, challenge.Purpose, challenge.Email)
	if err != nil {
		return OTPChallengeState{}, s.repositoryError(ctx, "auth.otp.state_limit_load_failed", challenge.Purpose, err)
	}
	return s.stateOf(challenge, limits), nil
}

func (s *OTPChallengeService) resendRateLimitDeadline(
	limits OTPIdentityLimits,
	now time.Time,
) time.Time {
	if limits.ResendWindowStartedAt.IsZero() || s.config.MaxResends <= 0 {
		return time.Time{}
	}
	deadline := limits.ResendWindowStartedAt.Add(s.config.CodeTTL)
	if limits.ResendCount >= s.config.MaxResends && now.Before(deadline) {
		return deadline
	}
	return time.Time{}
}

func (s *OTPChallengeService) stateOf(
	challenge domainotp.Challenge,
	limits OTPIdentityLimits,
) OTPChallengeState {
	now := s.now().UTC()
	resendCount := limits.ResendCount
	if limits.ResendWindowStartedAt.IsZero() || !now.Before(limits.ResendWindowStartedAt.Add(s.config.CodeTTL)) {
		resendCount = 0
	}
	state := OTPChallengeState{
		ChallengeID: challenge.ID,
		Purpose: challenge.Purpose,
		Status: challenge.Status,
		DeliveryPending: challenge.LatestDeliveryStatus.Active(),
		DeliveryKind: challenge.LatestDeliveryKind,
		DeliveryStatus: challenge.LatestDeliveryStatus,
		ServerNow: now,
		AttemptsRemaining: max(0, s.config.MaxAttempts-challenge.AttemptCount),
		ResendsRemaining: max(0, s.config.MaxResends-resendCount),
		ResendCooldownSeconds: int(s.config.ResendCooldown / time.Second),
	}
	lastSentAt := limits.LastSentAt
	if lastSentAt.IsZero() {
		lastSentAt = challenge.LastSentAt
	}
	if !lastSentAt.IsZero() {
		lastSent := lastSentAt
		state.LastSentAt = &lastSent
		resendAt := lastSentAt.Add(s.config.ResendCooldown)
		state.ResendAvailableAt = &resendAt
	}
	if deadline := s.resendRateLimitDeadline(limits, now); !deadline.IsZero() {
		state.ResendRateLimitAvailableAt = &deadline
	}
	if !challenge.ExpiresAt.IsZero() {
		expiresAt := challenge.ExpiresAt
		state.ExpiresAt = &expiresAt
	}
	state.CountdownStarted = !lastSentAt.IsZero() && !challenge.ExpiresAt.IsZero()
	if !challenge.LastDeliveryFailedAt.IsZero() {
		retryAt := challenge.LastDeliveryFailedAt.Add(s.config.DeliveryRetryCooldown)
		state.RetryAvailableAt = &retryAt
	}
	verificationRetryAt := limits.VerificationBlockedUntil
	if verificationRetryAt.IsZero() && challenge.Status == domainotp.StatusLocked {
		verificationRetryAt = challenge.UpdatedAt.Add(s.config.VerificationLockCooldown)
	}
	if !verificationRetryAt.IsZero() {
		state.VerificationRetryAvailableAt = &verificationRetryAt
	}
	return state
}

func validOTPCodeFormat(code string) bool {
	if len(code) != 6 {
		return false
	}
	for i := 0; i < len(code); i++ {
		if code[i] < '0' || code[i] > '9' {
			return false
		}
	}
	return true
}

func validateOTPIdentity(request OTPChallengeIdentity) error {
	if !request.Purpose.Valid() {
		return domainotp.ErrInvalidChallengeRequest
	}

	if request.Email == "" ||
		identity.NormalizeEmail(request.Email) != request.Email ||
		identity.ValidateEmailSyntax(request.Email) != nil {
		return domainotp.ErrInvalidChallengeRequest
	}

	switch request.Purpose {
	case domainotp.PurposeRegistration:
		if request.UserID != "" {
			return domainotp.ErrInvalidChallengeRequest
		}

	case domainotp.PurposeAccountRecovery:
		if !validUUID(request.UserID) {
			return domainotp.ErrInvalidChallengeRequest
		}
	}

	return nil
}

func (s *OTPChallengeService) repositoryError(
	ctx context.Context,
	event string,
	purpose domainotp.Purpose,
	err error,
) error {
	if err == nil {
		return nil
	}

	if ctxErr := ctx.Err(); ctxErr != nil {
		return ctxErr
	}

	knownErrors := []error{
		domainotp.ErrChallengeNotFound,
		domainotp.ErrChallengeAlreadyActive,
		domainotp.ErrChallengeNotPending,
		domainotp.ErrChallengeDeliveryPending,
		domainotp.ErrChallengeExpired,
		domainotp.ErrChallengeLocked,
		domainotp.ErrChallengeConflict,
		domainotp.ErrChallengeSuperseded,
		domainotp.ErrDeliveryAlreadyPending,
		domainotp.ErrDeliveryLeaseConflict,
		domainotp.ErrInvalidOTPCode,
		domainotp.ErrResendCooldown,
		domainotp.ErrResendLimit,
		domainotp.ErrResendRateLimited,
		domainotp.ErrEmailAlreadyRegistered,
		domainotp.ErrRecoveryBindingInvalid,
		domainotp.ErrChallengeUnavailable,
	}

	for _, known := range knownErrors {
		if errors.Is(err, known) {
			return err
		}
	}

	s.logFailure(
		ctx,
		event,
		"OTP_REPOSITORY_OPERATION_FAILED",
		purpose,
	)

	return domainotp.ErrChallengeUnavailable
}

func (s *OTPChallengeService) unavailable(
	ctx context.Context,
	event string,
	reasonCode string,
	purpose domainotp.Purpose,
) error {
	s.logFailure(ctx, event, reasonCode, purpose)
	return domainotp.ErrChallengeUnavailable
}

func (s *OTPChallengeService) logFailure(
	ctx context.Context,
	event string,
	reasonCode string,
	purpose domainotp.Purpose,
) {
	s.logger.ErrorContext(
		ctx,
		event,
		"component", "authentication",
		"purpose", purpose,
		"reason_code", reasonCode,
	)
}

func validUUID(value string) bool {
	if len(value) != 36 ||
		value[8] != '-' ||
		value[13] != '-' ||
		value[18] != '-' ||
		value[23] != '-' {
		return false
	}

	compact := make([]byte, 0, 32)

	for i := 0; i < len(value); i++ {
		if value[i] != '-' {
			compact = append(compact, value[i])
		}
	}

	if len(compact) != 32 {
		return false
	}

	_, err := hex.DecodeString(string(compact))
	return err == nil
}

func newOTPChallengeID() (string, error) {
	var value [16]byte

	if _, err := rand.Read(value[:]); err != nil {
		return "", err
	}

	// RFC 4122 UUID version 4 and variant bits.
	value[6] = (value[6] & 0x0f) | 0x40
	value[8] = (value[8] & 0x3f) | 0x80

	return hex.EncodeToString(value[0:4]) + "-" +
		hex.EncodeToString(value[4:6]) + "-" +
		hex.EncodeToString(value[6:8]) + "-" +
		hex.EncodeToString(value[8:10]) + "-" +
		hex.EncodeToString(value[10:16]), nil
}
