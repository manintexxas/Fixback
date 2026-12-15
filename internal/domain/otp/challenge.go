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
	switch p {
	case PurposeRegistration, PurposeAccountRecovery:
		return true
	default:
		return false
	}
}

type Status string

const (
	StatusPending    Status = "PENDING"
	StatusVerified   Status = "VERIFIED"
	StatusConsumed   Status = "CONSUMED"
	StatusExpired    Status = "EXPIRED"
	StatusLocked     Status = "LOCKED"
	StatusSuperseded Status = "SUPERSEDED"
)

func (s Status) Valid() bool {
	switch s {
	case StatusPending,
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

var (
	ErrInvalidChallengeRequest = errors.New("invalid OTP challenge request")
	ErrChallengeNotFound       = errors.New("OTP challenge not found")
	ErrChallengeAlreadyActive  = errors.New("an active OTP challenge already exists")
	ErrChallengeNotPending     = errors.New("OTP challenge is not pending")
	ErrChallengeExpired        = errors.New("OTP challenge expired")
	ErrChallengeLocked         = errors.New("OTP challenge is locked")
	ErrChallengeConflict       = errors.New("OTP challenge state conflict")
	ErrChallengeUnavailable    = errors.New("OTP challenge service unavailable")

	ErrInvalidOTPCode = errors.New("invalid OTP code")
	ErrResendCooldown = errors.New("OTP resend cooldown active")
	ErrResendLimit    = errors.New("OTP resend limit reached")

	ErrEmailAlreadyRegistered = errors.New("email is already registered")
	ErrRecoveryBindingInvalid = errors.New("recovery account binding is invalid")
)

// Challenge represents the persisted OTP lifecycle.
//
// CodeDigest must never contain the plaintext OTP.
// The digest is erased when the challenge leaves PENDING.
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
}

// VerifiedChallenge is the non-secret result of successful verification.
//
// It can be passed to registration/recovery grant orchestration.
// It does not contain the OTP or its digest.
type VerifiedChallenge struct {
	ID         string
	Purpose    Purpose
	Email      string
	UserID     string
	VerifiedAt time.Time
}
