package auth

import (
	"context"
	"crypto/rand"
	"encoding/hex"
	"errors"
	"log/slog"
	"strings"
	"time"

	"FB/internal/domain/identity"
	domainotp "FB/internal/domain/otp"
)

type OTPChallengeRepository interface {
	// Create inserts a new challenge.
	//
	// The database active-challenge unique index must reject a second
	// PENDING or VERIFIED challenge for the same purpose and email.
	Create(
		ctx context.Context,
		challenge domainotp.Challenge,
	) error

	FindByID(
		ctx context.Context,
		challengeID string,
	) (domainotp.Challenge, error)

	// MarkExpired atomically transitions an expired PENDING challenge
	// to EXPIRED and clears its digest.
	MarkExpired(
		ctx context.Context,
		challengeID string,
		expectedGeneration int64,
		now time.Time,
	) error

	// RecordFailedAttempt must atomically increment attempt_count.
	// It must transition the challenge to LOCKED and clear code_digest
	// when the new count reaches maxAttempts.
	RecordFailedAttempt(
		ctx context.Context,
		challengeID string,
		expectedGeneration int64,
		maxAttempts int,
		now time.Time,
	) (locked bool, err error)

	// MarkVerified must conditionally transition PENDING to VERIFIED.
	// It must check generation, expiry, status, and expectedDigest.
	MarkVerified(
		ctx context.Context,
		challengeID string,
		expectedGeneration int64,
		expectedDigest []byte,
		now time.Time,
	) error

	// Rotate must atomically:
	//   - verify the old status, generation, and digest,
	//   - verify cooldown and resend/attempt limits,
	//   - replace the digest,
	//   - increment resend_count and code_generation exactly once,
	//   - preserve attempt_count,
	//   - return the challenge to PENDING.
	Rotate(
		ctx context.Context,
		command OTPChallengeRotation,
	) error

	// ConsumeVerified must transition VERIFIED to CONSUMED.
	//
	// Batch 2C must make this operation transaction-compatible with
	// Registration Grant or Recovery Grant creation. Do not create a
	// grant and consume its challenge in separate independent commits.
	ConsumeVerified(
		ctx context.Context,
		verified domainotp.VerifiedChallenge,
		consumedAt time.Time,
	) error
}

type OTPChallengeRotation struct {
	ChallengeID string

	ExpectedGeneration int64
	ExpectedStatus     domainotp.Status
	ExpectedDigest     []byte

	NextDigest []byte

	SentAt    time.Time
	ExpiresAt time.Time

	ResendCooldown time.Duration
	MaxResends     int
	MaxAttempts    int
}

type OTPCodeManager interface {
	Generate() (string, error)
	Digest(challenge domainotp.Challenge, code string) ([]byte, error)
	Matches(challenge domainotp.Challenge, code string) bool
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

type IssueOTPRequest struct {
	Purpose domainotp.Purpose
	Email   string

	// UserID must come from a server-side account lookup.
	// Never populate this field directly from an HTTP request.
	UserID string
}

type IssuedOTP struct {
	ChallengeID string            `json:"challenge_id"`
	Purpose     domainotp.Purpose `json:"purpose"`
	ExpiresAt   time.Time         `json:"expires_at"`

	// Code is intended only for the internal email delivery flow.
	// It must never be included in an HTTP response or application log.
	Code string `json:"-"`
}

type OTPChallengeService struct {
	repository OTPChallengeRepository
	codes      OTPCodeManager
	config     OTPChallengeConfig
	logger     *slog.Logger
	now        func() time.Time
}

func NewOTPChallengeService(
	repository OTPChallengeRepository,
	codes OTPCodeManager,
	config OTPChallengeConfig,
	logger *slog.Logger,
) (*OTPChallengeService, error) {
	if repository == nil {
		return nil, errors.New("OTP challenge repository is required")
	}

	if codes == nil {
		return nil, errors.New("OTP code manager is required")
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
		config:     config,
		logger:     logger,
		now:        time.Now,
	}, nil
}

// Issue creates the initial OTP challenge.
//
// The returned plaintext code is transient and must be passed only to
// the internal email delivery component.
//
// An active challenge for the same purpose and email is not replaced.
// The caller must use Resend with the existing challenge ID instead.
func (s *OTPChallengeService) Issue(
	ctx context.Context,
	request IssueOTPRequest,
) (IssuedOTP, error) {
	if err := ctx.Err(); err != nil {
		return IssuedOTP{}, err
	}

	if err := validateIssueOTPRequest(request); err != nil {
		return IssuedOTP{}, err
	}

	now := s.now().UTC()
	expiresAt := now.Add(s.config.CodeTTL)

	challengeID, err := newOTPChallengeID()
	if err != nil {
		s.logFailure(
			ctx,
			"auth.otp.issue_failed",
			"OTP_ID_GENERATION_FAILED",
			request.Purpose,
		)

		return IssuedOTP{}, domainotp.ErrChallengeUnavailable
	}

	code, err := s.codes.Generate()
	if err != nil {
		s.logFailure(
			ctx,
			"auth.otp.issue_failed",
			"OTP_GENERATION_FAILED",
			request.Purpose,
		)

		return IssuedOTP{}, domainotp.ErrChallengeUnavailable
	}

	challenge := domainotp.Challenge{
		ID:             challengeID,
		Purpose:        request.Purpose,
		Email:          request.Email,
		UserID:         request.UserID,
		Status:         domainotp.StatusPending,
		AttemptCount:   0,
		ResendCount:    0,
		CodeGeneration: 1,

		CreatedAt:  now,
		UpdatedAt:  now,
		LastSentAt: now,
		ExpiresAt:  expiresAt,
	}

	digest, err := s.codes.Digest(challenge, code)
	if err != nil {
		s.logFailure(
			ctx,
			"auth.otp.issue_failed",
			"OTP_DIGEST_GENERATION_FAILED",
			request.Purpose,
		)

		return IssuedOTP{}, domainotp.ErrChallengeUnavailable
	}

	challenge.CodeDigest = digest

	if err := s.repository.Create(ctx, challenge); err != nil {
		return IssuedOTP{}, s.repositoryError(
			ctx,
			"auth.otp.issue_failed",
			request.Purpose,
			err,
		)
	}

	s.logger.InfoContext(
		ctx,
		"auth.otp.issued",
		"challenge_id", challenge.ID,
		"purpose", challenge.Purpose,
		"expires_at", challenge.ExpiresAt,
	)

	return IssuedOTP{
		ChallengeID: challenge.ID,
		Purpose:     challenge.Purpose,
		ExpiresAt:   challenge.ExpiresAt,
		Code:        code,
	}, nil
}

// Verify checks a submitted six-digit OTP.
//
// Every invalid code submission consumes one attempt, including malformed
// ASCII input and non-ASCII input. The plaintext code is never persisted.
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

	// A purpose mismatch must not reveal whether another challenge exists.
	if challenge.Purpose != purpose {
		return domainotp.VerifiedChallenge{}, domainotp.ErrChallengeNotFound
	}

	switch challenge.Status {
	case domainotp.StatusLocked:
		return domainotp.VerifiedChallenge{}, domainotp.ErrChallengeLocked

	case domainotp.StatusExpired:
		return domainotp.VerifiedChallenge{}, domainotp.ErrChallengeExpired

	case domainotp.StatusPending:
		// Continue.

	default:
		return domainotp.VerifiedChallenge{}, domainotp.ErrChallengeNotPending
	}

	if challenge.AttemptCount >= s.config.MaxAttempts {
		return domainotp.VerifiedChallenge{}, domainotp.ErrChallengeLocked
	}

	if len(challenge.CodeDigest) != 32 {
		s.logFailure(
			ctx,
			"auth.otp.verify_failed",
			"OTP_DIGEST_STATE_INVALID",
			purpose,
		)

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
				"auth.otp.expire_failed",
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

// Resend rotates the OTP on the existing challenge.
//
// The repository must enforce cooldown and limits atomically. Application
// checks are early rejection only; they are not the concurrency guard.
func (s *OTPChallengeService) Resend(
	ctx context.Context,
	challengeID string,
	purpose domainotp.Purpose,
) (IssuedOTP, error) {
	if err := ctx.Err(); err != nil {
		return IssuedOTP{}, err
	}

	if !validUUID(challengeID) || !purpose.Valid() {
		return IssuedOTP{}, domainotp.ErrChallengeNotFound
	}

	challenge, err := s.repository.FindByID(ctx, challengeID)
	if err != nil {
		return IssuedOTP{}, s.repositoryError(
			ctx,
			"auth.otp.resend_load_failed",
			purpose,
			err,
		)
	}

	if challenge.Purpose != purpose {
		return IssuedOTP{}, domainotp.ErrChallengeNotFound
	}

	if challenge.Status == domainotp.StatusLocked {
		return IssuedOTP{}, domainotp.ErrChallengeLocked
	}

	now := s.now().UTC()

	// Materialize expiry before attempting a rotation.
	// This also clears the previous digest before an EXPIRED -> PENDING
	// transition.
	if challenge.Status == domainotp.StatusPending &&
		!now.Before(challenge.ExpiresAt) {

		if err := s.repository.MarkExpired(
			ctx,
			challenge.ID,
			challenge.CodeGeneration,
			now,
		); err != nil {
			return IssuedOTP{}, s.repositoryError(
				ctx,
				"auth.otp.resend_expire_failed",
				purpose,
				err,
			)
		}

		challenge.Status = domainotp.StatusExpired
		challenge.CodeDigest = nil
	}

	if challenge.Status != domainotp.StatusPending &&
		challenge.Status != domainotp.StatusExpired {
		return IssuedOTP{}, domainotp.ErrChallengeNotPending
	}

	if challenge.AttemptCount >= s.config.MaxAttempts {
		return IssuedOTP{}, domainotp.ErrChallengeLocked
	}

	if challenge.ResendCount >= s.config.MaxResends {
		return IssuedOTP{}, domainotp.ErrResendLimit
	}

	if challenge.LastSentAt.IsZero() {
		s.logFailure(
			ctx,
			"auth.otp.resend_failed",
			"OTP_LAST_SENT_TIMESTAMP_INVALID",
			purpose,
		)

		return IssuedOTP{}, domainotp.ErrChallengeUnavailable
	}

	nextAllowedAt := challenge.LastSentAt.Add(s.config.ResendCooldown)
	if now.Before(nextAllowedAt) {
		return IssuedOTP{}, domainotp.ErrResendCooldown
	}

	if challenge.CodeGeneration >= int64(1<<63-1) {
		return IssuedOTP{}, domainotp.ErrChallengeUnavailable
	}

	switch challenge.Status {
	case domainotp.StatusPending:
		if len(challenge.CodeDigest) != 32 {
			return IssuedOTP{}, domainotp.ErrChallengeUnavailable
		}

	case domainotp.StatusExpired:
		if len(challenge.CodeDigest) != 0 {
			return IssuedOTP{}, domainotp.ErrChallengeUnavailable
		}
	}

	code, err := s.codes.Generate()
	if err != nil {
		s.logFailure(
			ctx,
			"auth.otp.resend_failed",
			"OTP_GENERATION_FAILED",
			purpose,
		)

		return IssuedOTP{}, domainotp.ErrChallengeUnavailable
	}

	nextChallenge := challenge
	nextChallenge.CodeGeneration++
	nextChallenge.Status = domainotp.StatusPending
	nextChallenge.CodeDigest = nil

	digest, err := s.codes.Digest(nextChallenge, code)
	if err != nil {
		s.logFailure(
			ctx,
			"auth.otp.resend_failed",
			"OTP_DIGEST_GENERATION_FAILED",
			purpose,
		)

		return IssuedOTP{}, domainotp.ErrChallengeUnavailable
	}

	expiresAt := now.Add(s.config.CodeTTL)

	rotation := OTPChallengeRotation{
		ChallengeID: challenge.ID,

		ExpectedGeneration: challenge.CodeGeneration,
		ExpectedStatus:     challenge.Status,
		ExpectedDigest:     append([]byte(nil), challenge.CodeDigest...),

		NextDigest: digest,

		SentAt:    now,
		ExpiresAt: expiresAt,

		ResendCooldown: s.config.ResendCooldown,
		MaxResends:     s.config.MaxResends,
		MaxAttempts:    s.config.MaxAttempts,
	}

	if err := s.repository.Rotate(ctx, rotation); err != nil {
		return IssuedOTP{}, s.repositoryError(
			ctx,
			"auth.otp.resend_commit_failed",
			purpose,
			err,
		)
	}

	s.logger.InfoContext(
		ctx,
		"auth.otp.resent",
		"challenge_id", challenge.ID,
		"purpose", challenge.Purpose,
		"next_generation", nextChallenge.CodeGeneration,
		"expires_at", expiresAt,
	)

	return IssuedOTP{
		ChallengeID: challenge.ID,
		Purpose:     challenge.Purpose,
		ExpiresAt:   expiresAt,
		Code:        code,
	}, nil
}

// ConsumeVerified is intended for the registration/recovery grant
// orchestration in later sub-batches.
//
// The PostgreSQL implementation must perform this transition in the same
// transaction that creates the corresponding grant.
func (s *OTPChallengeService) ConsumeVerified(
	ctx context.Context,
	verified domainotp.VerifiedChallenge,
) error {
	if err := ctx.Err(); err != nil {
		return err
	}

	if !validUUID(verified.ID) ||
		!verified.Purpose.Valid() ||
		verified.Email == "" ||
		verified.VerifiedAt.IsZero() {
		return domainotp.ErrInvalidChallengeRequest
	}

	if identity.NormalizeEmail(verified.Email) != verified.Email ||
		identity.ValidateEmailSyntax(verified.Email) != nil {
		return domainotp.ErrInvalidChallengeRequest
	}

	switch verified.Purpose {
	case domainotp.PurposeRegistration:
		if verified.UserID != "" {
			return domainotp.ErrInvalidChallengeRequest
		}

	case domainotp.PurposeAccountRecovery:
		if !validUUID(verified.UserID) {
			return domainotp.ErrInvalidChallengeRequest
		}
	}

	if err := s.repository.ConsumeVerified(
		ctx,
		verified,
		s.now().UTC(),
	); err != nil {
		return s.repositoryError(
			ctx,
			"auth.otp.consume_failed",
			verified.Purpose,
			err,
		)
	}

	return nil
}

func validateIssueOTPRequest(request IssueOTPRequest) error {
	if !request.Purpose.Valid() {
		return domainotp.ErrInvalidChallengeRequest
	}

	// Require canonical input. Do not silently normalize email inside
	// the OTP service.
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
		domainotp.ErrChallengeExpired,
		domainotp.ErrChallengeLocked,
		domainotp.ErrChallengeConflict,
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

	// Do not expose database driver errors to application callers.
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
	if len(value) != 36 {
		return false
	}

	if value[8] != '-' ||
		value[13] != '-' ||
		value[18] != '-' ||
		value[23] != '-' {
		return false
	}

	compact := strings.ReplaceAll(value, "-", "")
	if len(compact) != 32 {
		return false
	}

	_, err := hex.DecodeString(compact)
	return err == nil
}

func cryptoRead(destination []byte) (int, error) {
	return rand.Read(destination)
}

func formatUUID(value [16]byte) string {
	return hex.EncodeToString(value[0:4]) + "-" +
		hex.EncodeToString(value[4:6]) + "-" +
		hex.EncodeToString(value[6:8]) + "-" +
		hex.EncodeToString(value[8:10]) + "-" +
		hex.EncodeToString(value[10:16])
}

func newOTPChallengeID() (string, error) {
	var value [16]byte

	if _, err := rand.Read(value[:]); err != nil {
		return "", err
	}

	value[6] = (value[6] & 0x0f) | 0x40
	value[8] = (value[8] & 0x3f) | 0x80

	return formatUUID(value), nil
}
