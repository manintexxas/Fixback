package otp

import (
	"errors"
	"time"
)

type Purpose string

const (
	PurposeRegistration    Purpose = "REGISTRATION"
	PurposeAccountRecovery Purpose = "ACCOUNT_RECOVERY"
)

func (p Purpose) Valid() bool {
	return p == PurposeRegistration ||
		p == PurposeAccountRecovery
}

type Status string

const (
	StatusDeliveryPending Status = "DELIVERY_PENDING"
	StatusPending         Status = "PENDING"
	StatusVerified        Status = "VERIFIED"
	StatusConsumed        Status = "CONSUMED"
	StatusExpired         Status = "EXPIRED"
	StatusLocked          Status = "LOCKED"
	StatusSuperseded      Status = "SUPERSEDED"
)

func (s Status) Valid() bool {
	switch s {
	case StatusDeliveryPending,
		StatusPending,
		StatusVerified,
		StatusConsumed,
		StatusExpired,
		StatusLocked,
		StatusSuperseded:
		return true
	default:
		return false
	}
}

type DeliveryKind string

const (
	DeliveryInitial DeliveryKind = "INITIAL"
	DeliveryResend  DeliveryKind = "RESEND"
)

func (k DeliveryKind) Valid() bool {
	return k == DeliveryInitial || k == DeliveryResend
}

type DeliveryStatus string

const (
	DeliveryQueued     DeliveryStatus = "QUEUED"
	DeliveryProcessing DeliveryStatus = "PROCESSING"
	DeliverySent       DeliveryStatus = "SENT"
	DeliveryFailed     DeliveryStatus = "FAILED"
	DeliveryCancelled  DeliveryStatus = "CANCELLED"
)

func (s DeliveryStatus) Active() bool {
	return s == DeliveryQueued || s == DeliveryProcessing
}

type ChallengeLockedError struct {
	RetryAfter time.Duration
}

func (e *ChallengeLockedError) Error() string {
	return ErrChallengeLocked.Error()
}

func (e *ChallengeLockedError) Unwrap() error {
	return ErrChallengeLocked
}

func NewChallengeLockedError(retryAfter time.Duration) error {
	if retryAfter <= 0 {
		return ErrChallengeLocked
	}
	return &ChallengeLockedError{RetryAfter: retryAfter}
}

func (e *ChallengeLockedError) RetryAfterSeconds() int {
	if e == nil || e.RetryAfter <= 0 {
		return 0
	}
	seconds := int(e.RetryAfter / time.Second)
	if e.RetryAfter%time.Second != 0 {
		seconds++
	}
	return seconds
}

type ResendRateLimitedError struct {
	RetryAfter time.Duration
}

func (e *ResendRateLimitedError) Error() string { return ErrResendRateLimited.Error() }
func (e *ResendRateLimitedError) Unwrap() error { return ErrResendRateLimited }

func NewResendRateLimitedError(retryAfter time.Duration) error {
	if retryAfter <= 0 {
		return ErrResendRateLimited
	}
	return &ResendRateLimitedError{RetryAfter: retryAfter}
}

func (e *ResendRateLimitedError) RetryAfterSeconds() int {
	if e == nil || e.RetryAfter <= 0 {
		return 0
	}
	seconds := int(e.RetryAfter / time.Second)
	if e.RetryAfter%time.Second != 0 {
		seconds++
	}
	return seconds
}


var (
	ErrInvalidChallengeRequest  = errors.New("invalid OTP challenge request")
	ErrChallengeNotFound        = errors.New("OTP challenge not found")
	ErrChallengeAlreadyActive   = errors.New("an active OTP challenge already exists")
	ErrChallengeNotPending      = errors.New("OTP challenge is not pending")
	ErrChallengeDeliveryPending = errors.New("OTP email delivery is pending")
	ErrChallengeExpired         = errors.New("OTP challenge expired")
	ErrChallengeLocked          = errors.New("OTP challenge is locked")
	ErrChallengeConflict        = errors.New("OTP challenge state conflict")
	ErrChallengeSuperseded      = errors.New("OTP challenge was superseded")
	ErrChallengeUnavailable     = errors.New("OTP challenge service unavailable")

	ErrInvalidOTPCode         = errors.New("invalid OTP code")
	ErrDeliveryAlreadyPending = errors.New("OTP delivery is already pending")
	ErrDeliveryLeaseConflict  = errors.New("OTP delivery lease conflict")

	ErrResendCooldown       = errors.New("OTP resend cooldown active")
	ErrDeliveryRetryCooldown = errors.New("OTP delivery retry cooldown active")
	ErrResendLimit           = errors.New("OTP resend limit reached")
	ErrResendRateLimited    = errors.New("OTP resend rate limit active")

	ErrEmailAlreadyRegistered = errors.New("email is already registered")
	ErrRecoveryBindingInvalid = errors.New("recovery account binding is invalid")
)

type Challenge struct {
	ID             string
	Purpose        Purpose
	Email          string
	UserID         string
	CodeDigest     []byte
	Status         Status
	AttemptCount   int
	ResendCount    int
	CodeGeneration int64

	CreatedAt  time.Time
	UpdatedAt  time.Time
	LastSentAt time.Time
	ExpiresAt  time.Time

	VerifiedAt *time.Time
	ConsumedAt *time.Time

	// Latest outbox delivery. These are populated by the repository,
	// not read from columns in auth_email_otp_challenges.
	LatestDeliveryKind       DeliveryKind
	LatestDeliveryStatus     DeliveryStatus
	LatestDeliveryGeneration int64
	LastDeliveryFailedAt     time.Time
}

// VerifiedChallenge is the non-secret result of successful verification.
// It can be passed to registration/recovery grant orchestration.
// It does not contain the OTP or its digest.
type VerifiedChallenge struct {
	ID         string
	Purpose    Purpose
	Email      string
	UserID     string
	VerifiedAt time.Time
}
