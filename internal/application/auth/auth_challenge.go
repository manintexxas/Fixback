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
	// FindLatestByIdentity returns the latest reusable challenge for
	// this identity. CONSUMED and SUPERSEDED records are excluded.
	//
	// The query must match:
	//   REGISTRATION: purpose + email + user_id IS NULL
	//   RECOVERY: purpose + email + server-resolved user_id
	//
	// It must also return the currently active outbox delivery, if any.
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

	// Creates the challenge and initial outbox row in one transaction.
	// The challenge starts in DELIVERY_PENDING with no active digest,
	// last_sent_at, or expires_at.
	CreateWithInitialDelivery(
		ctx context.Context,
		challenge domainotp.Challenge,
		delivery domainotp.Delivery,
	) error

	// Creates a resend outbox row atomically with the challenge check.
	//
	// For PENDING, the currently delivered OTP remains active.
	// For EXPIRED, the challenge transitions to DELIVERY_PENDING.
	// Cooldown, resend limit, attempt limit, current generation,
	// expected digest, and active outbox uniqueness must be checked
	// inside the same database transaction.
	QueueResend(
		ctx context.Context,
		command OTPResendCommand,
	) error

	// MarkExpired must not expire a challenge while an active resend
	// delivery exists. It clears the digest when expiration is applied.
	MarkExpired(
		ctx context.Context,
		challengeID string,
		expectedGeneration int64,
		now time.Time,
	) error

	// Atomically increments attempt_count. When the limit is reached,
	// transitions to LOCKED and clears code_digest.
	RecordFailedAttempt(
		ctx context.Context,
		challengeID string,
		expectedGeneration int64,
		expectedDigest []byte,
		maxAttempts int,
		now time.Time,
	) (locked bool, err error)

	// Atomically changes PENDING to VERIFIED and clears code_digest.
	// It must compare expected generation and digest.
	// It must cancel queued outbox work for this challenge.
	MarkVerified(
		ctx context.Context,
		challengeID string,
		expectedGeneration int64,
		expectedDigest []byte,
		now time.Time,
	) error

	// Requeues the latest FAILED delivery for an explicit user retry.
	// It reuses the same encrypted OTP, digest, and generation.
	// It must not increment challenge resend_count or code_generation.
	RequeueFailedDelivery(
		ctx context.Context,
		challengeID string,
		expectedDeliveryGeneration int64,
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
}

type OTPCodeManager interface {
	Generate() (string, error)
	Digest(challenge domainotp.Challenge, code string) ([]byte, error)
	Matches(challenge domainotp.Challenge, code string) bool
}

// Implemented by the infrastructure security adapter.
// The encryption key must be separate from the HMAC key.
type OTPDeliveryProtector interface {
	Encrypt(
		challenge domainotp.Challenge,
		generation int64,
		code string,
	) (domainotp.EncryptedCode, error)
}

// Worker-side repository contract for Batch 2C.
//
// Completion must update the challenge and outbox record in one
// transaction. Retry and failure operations must validate the lease.
type OTPDeliveryWorkerRepository interface {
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
	SendOTP(
		ctx context.Context,
		email string,
		purpose domainotp.Purpose,
		code string,
	) error
}

type OTPChallengeConfig struct {
	CodeTTL        time.Duration
	MaxAttempts    int
	ResendCooldown time.Duration
	MaxResends     int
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

	return nil
}

type OTPChallengeIdentity struct {
	Purpose domainotp.Purpose
	Email   string

	// For ACCOUNT_RECOVERY this must be resolved by the backend.
	// Never accept an arbitrary user ID directly from the client.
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
	LastSentAt        *time.Time `json:"last_sent_at,omitempty"`
	ExpiresAt         *time.Time `json:"expires_at,omitempty"`
	ResendAvailableAt *time.Time `json:"resend_available_at,omitempty"`

	AttemptsRemaining int `json:"attempts_remaining"`
	ResendsRemaining  int `json:"resends_remaining"`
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

// StartOrResume either returns the latest challenge state or creates
// exactly one initial challenge and outbox delivery.
//
// Calling this method again for the same identity never generates a
// new OTP or queues another email while a reusable challenge exists.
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
		ctx,
		request.Purpose,
		request.Email,
		request.UserID,
	)
	if err != nil {
		return OTPChallengeState{}, s.repositoryError(
			ctx,
			"auth.otp.resume_failed",
			request.Purpose,
			err,
		)
	}
	if found {
		return s.stateOf(existing), nil
	}

	now := s.now().UTC()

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

		// last_sent_at and expires_at deliberately remain zero.
		// They are set only after SMTP accepts the email.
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
	); err != nil {
		if errors.Is(err, domainotp.ErrChallengeAlreadyActive) {
			// Another concurrent request created the challenge first.
			return s.GetState(ctx, request)
		}

		return OTPChallengeState{}, s.repositoryError(
			ctx,
			"auth.otp.issue_failed",
			request.Purpose,
			err,
		)
	}

	challenge.PendingDeliveryKind = domainotp.DeliveryInitial
	challenge.PendingDeliveryStatus = domainotp.DeliveryQueued

	s.logger.InfoContext(
		ctx,
		"auth.otp.delivery_queued",
		"challenge_id", challenge.ID,
		"purpose", challenge.Purpose,
		"delivery_kind", domainotp.DeliveryInitial,
	)

	return s.stateOf(challenge), nil
}

// GetState is used when the user reopens the OTP screen.
// It is a read-only operation and must never generate or send an OTP.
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

	return s.stateOf(challenge), nil
}

// RequestResend queues a new email for the existing account challenge.
//
// It does not replace the active digest. The current OTP remains valid
// until the worker confirms successful SMTP acceptance and atomically
// activates the new digest.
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
		ctx,
		request.Purpose,
		request.Email,
		request.UserID,
	)
	if err != nil {
		return OTPChallengeState{}, s.repositoryError(
			ctx,
			"auth.otp.resend_load_failed",
			request.Purpose,
			err,
		)
	}
	if !found {
		return OTPChallengeState{}, domainotp.ErrChallengeNotFound
	}

	if challenge.LatestDeliveryStatus.Active() {
		return s.stateOf(challenge), nil
	}

	if challenge.LatestDeliveryStatus == domainotp.DeliveryFailed {
		if err := s.repository.RequeueFailedDelivery(
			ctx,
			challenge.ID,
			challenge.LatestDeliveryGeneration,
			now,
		); err != nil {
			return OTPChallengeState{}, s.repositoryError(
				ctx,
				"auth.otp.delivery_retry_failed",
				request.Purpose,
				err,
			)
		}

		return s.GetState(ctx, request)
	}

	// A queued or processing delivery already exists.
	// Repeated clicks or opening the screen do not create another email.
	if challenge.PendingDeliveryStatus.Active() {
		return s.stateOf(challenge), nil
	}

	now := s.now().UTC()

	if challenge.Status == domainotp.StatusPending {
		if challenge.ExpiresAt.IsZero() {
			return OTPChallengeState{}, domainotp.ErrChallengeUnavailable
		}

		if !now.Before(challenge.ExpiresAt) {
			if err := s.repository.MarkExpired(
				ctx,
				challenge.ID,
				challenge.CodeGeneration,
				now,
			); err != nil {
				return OTPChallengeState{}, s.repositoryError(
					ctx,
					"auth.otp.resend_expire_failed",
					request.Purpose,
					err,
				)
			}

			challenge, err = s.repository.FindByID(ctx, challenge.ID)
			if err != nil {
				return OTPChallengeState{}, s.repositoryError(
					ctx,
					"auth.otp.resend_reload_failed",
					request.Purpose,
					err,
				)
			}

			// A resend could have been queued by a concurrent request.
			if challenge.PendingDeliveryStatus.Active() {
				return s.stateOf(challenge), nil
			}
		}
	}

	switch challenge.Status {
	case domainotp.StatusPending, domainotp.StatusExpired:
		// Resend is allowed.

	case domainotp.StatusLocked:
		return OTPChallengeState{}, domainotp.ErrChallengeLocked

	case domainotp.StatusDeliveryPending:
		return s.stateOf(challenge), domainotp.ErrChallengeDeliveryPending

	case domainotp.StatusVerified:
		return OTPChallengeState{}, domainotp.ErrChallengeNotPending

	case domainotp.StatusConsumed:
		return OTPChallengeState{}, domainotp.ErrChallengeNotPending

	case domainotp.StatusSuperseded:
		return OTPChallengeState{}, domainotp.ErrChallengeSuperseded

	default:
		return OTPChallengeState{}, domainotp.ErrChallengeNotPending
	}

	if challenge.AttemptCount >= s.config.MaxAttempts {
		return OTPChallengeState{}, domainotp.ErrChallengeLocked
	}

	if challenge.ResendCount >= s.config.MaxResends {
		return OTPChallengeState{}, domainotp.ErrResendLimit
	}

	if challenge.LastSentAt.IsZero() {
		return OTPChallengeState{}, domainotp.ErrChallengeUnavailable
	}

	nextAllowedAt := challenge.LastSentAt.Add(s.config.ResendCooldown)
	if now.Before(nextAllowedAt) {
		return OTPChallengeState{}, domainotp.ErrResendCooldown
	}

	if challenge.CodeGeneration <= 0 ||
		challenge.CodeGeneration >= int64(1<<63-1) {
		return OTPChallengeState{}, domainotp.ErrChallengeUnavailable
	}

	nextGeneration := challenge.CodeGeneration + 1

	deliveryID, err := newOTPChallengeID()
	if err != nil {
		return OTPChallengeState{}, s.unavailable(
			ctx,
			"auth.otp.resend_failed",
			"OTP_DELIVERY_ID_GENERATION_FAILED",
			request.Purpose,
		)
	}

	code, err := s.codes.Generate()
	if err != nil {
		return OTPChallengeState{}, s.unavailable(
			ctx,
			"auth.otp.resend_failed",
			"OTP_GENERATION_FAILED",
			request.Purpose,
		)
	}

	nextChallenge := challenge
	nextChallenge.CodeGeneration = nextGeneration

	digest, err := s.codes.Digest(nextChallenge, code)
	if err != nil {
		return OTPChallengeState{}, s.unavailable(
			ctx,
			"auth.otp.resend_failed",
			"OTP_DIGEST_GENERATION_FAILED",
			request.Purpose,
		)
	}

	encrypted, err := s.protector.Encrypt(
		nextChallenge,
		nextGeneration,
		code,
	)
	if err != nil {
		return OTPChallengeState{}, s.unavailable(
			ctx,
			"auth.otp.resend_failed",
			"OTP_ENCRYPTION_FAILED",
			request.Purpose,
		)
	}

	delivery := domainotp.Delivery{
		ID:                 deliveryID,
		ChallengeID:        challenge.ID,
		Kind:               domainotp.DeliveryResend,
		Status:             domainotp.DeliveryQueued,
		Generation:         nextGeneration,
		ExpectedStatus:     challenge.Status,
		ExpectedGeneration: challenge.CodeGeneration,
		ExpectedDigest:     append([]byte(nil), challenge.CodeDigest...),
		CodeDigest:         digest,
		EncryptedCode:      encrypted,
		AvailableAt:        now,
		CreatedAt:          now,
		UpdatedAt:          now,
	}

	command := OTPResendCommand{
		ChallengeID:        challenge.ID,
		ExpectedStatus:     challenge.Status,
		ExpectedGeneration: challenge.CodeGeneration,
		ExpectedDigest:     append([]byte(nil), challenge.CodeDigest...),
		Delivery:           delivery,
		RequestedAt:        now,
		ResendCooldown:     s.config.ResendCooldown,
		MaxResends:         s.config.MaxResends,
		MaxAttempts:        s.config.MaxAttempts,
	}

	if err := s.repository.QueueResend(ctx, command); err != nil {
		if errors.Is(err, domainotp.ErrDeliveryAlreadyPending) {
			return s.GetState(ctx, request)
		}

		return OTPChallengeState{}, s.repositoryError(
			ctx,
			"auth.otp.resend_queue_failed",
			request.Purpose,
			err,
		)
	}

	updated, found, err := s.repository.FindLatestByIdentity(
		ctx,
		request.Purpose,
		request.Email,
		request.UserID,
	)
	if err != nil {
		return OTPChallengeState{}, s.repositoryError(
			ctx,
			"auth.otp.resend_reload_failed",
			request.Purpose,
			err,
		)
	}
	if !found {
		return OTPChallengeState{}, domainotp.ErrChallengeUnavailable
	}

	s.logger.InfoContext(
		ctx,
		"auth.otp.resend_queued",
		"challenge_id", challenge.ID,
		"purpose", challenge.Purpose,
		"generation", nextGeneration,
	)

	return s.stateOf(updated), nil
}

// Verify only accepts a code that has been successfully delivered.
//
// During a resend, the previously delivered OTP remains valid until
// the new delivery is successfully committed.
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

	switch challenge.Status {
	case domainotp.StatusDeliveryPending:
		return domainotp.VerifiedChallenge{}, domainotp.ErrChallengeDeliveryPending

	case domainotp.StatusLocked:
		return domainotp.VerifiedChallenge{}, domainotp.ErrChallengeLocked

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

	now := s.now().UTC()

	if !now.Before(challenge.ExpiresAt) {
		if err := s.repository.MarkExpired(
			ctx,
			challenge.ID,
			challenge.CodeGeneration,
			now,
		); err != nil {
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

			return domainotp.VerifiedChallenge{}, domainotp.ErrChallengeLocked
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

func (s *OTPChallengeService) stateOf(
	challenge domainotp.Challenge,
) OTPChallengeState {
	state := OTPChallengeState{
		ChallengeID: challenge.ID,
		Purpose:     challenge.Purpose,
		Status:      challenge.Status,

		DeliveryPending: challenge.PendingDeliveryStatus.Active(),
		DeliveryKind:    challenge.PendingDeliveryKind,
		DeliveryStatus:  challenge.PendingDeliveryStatus,

		AttemptsRemaining: max(
			0,
			s.config.MaxAttempts-challenge.AttemptCount,
		),
		ResendsRemaining: max(
			0,
			s.config.MaxResends-challenge.ResendCount,
		),
	}

	if !challenge.LastSentAt.IsZero() {
		lastSent := challenge.LastSentAt
		state.LastSentAt = &lastSent

		resendAt := lastSent.Add(s.config.ResendCooldown)
		state.ResendAvailableAt = &resendAt
	}

	if !challenge.ExpiresAt.IsZero() {
		expiresAt := challenge.ExpiresAt
		state.ExpiresAt = &expiresAt
	}

	state.CountdownStarted =
		!challenge.LastSentAt.IsZero() &&
			!challenge.ExpiresAt.IsZero() &&
			(challenge.Status == domainotp.StatusPending ||
				challenge.Status == domainotp.StatusVerified)

	return state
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

	value[6] = (value[6] & 0x0f) | 0x40
	value[8] = (value[8] & 0x3f) | 0x80

	return hex.EncodeToString(value[0:4]) + "-" +
		hex.EncodeToString(value[4:6]) + "-" +
		hex.EncodeToString(value[6:8]) + "-" +
		hex.EncodeToString(value[8:10]) + "-" +
		hex.EncodeToString(value[10:16]), nil
}
