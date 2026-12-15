package accountrecovery

import (
	"errors"
	"time"

	"FB/internal/domain/identity"
)

type GrantStatus string

const (
	GrantStatusActive   GrantStatus = "ACTIVE"
	GrantStatusConsumed GrantStatus = "CONSUMED"
	GrantStatusExpired  GrantStatus = "EXPIRED"
	GrantStatusRevoked  GrantStatus = "REVOKED"
)

func (s GrantStatus) Valid() bool {
	switch s {
	case GrantStatusActive,
		GrantStatusConsumed,
		GrantStatusExpired,
		GrantStatusRevoked:
		return true
	default:
		return false
	}
}

var (
	ErrInvalidRecoveryRequest = errors.New(
		"invalid account recovery request",
	)

	ErrRecoveryAccountNotFound = errors.New(
		"recovery account not found",
	)

	ErrInvalidGrantRequest = errors.New(
		"invalid account recovery grant request",
	)

	ErrGrantNotFound = errors.New(
		"account recovery grant not found",
	)

	ErrGrantSourceNotVerified = errors.New(
		"account recovery OTP challenge is not verified",
	)

	ErrGrantAlreadyActive = errors.New(
		"an active account recovery grant already exists",
	)

	ErrGrantExpired = errors.New(
		"account recovery grant expired",
	)

	ErrGrantConsumed = errors.New(
		"account recovery grant already consumed",
	)

	ErrGrantRevoked = errors.New(
		"account recovery grant revoked",
	)

	ErrGrantConflict = errors.New(
		"account recovery grant state conflict",
	)

	ErrGrantUnavailable = errors.New(
		"account recovery grant service unavailable",
	)

	ErrInvalidUsername = errors.New(
		"invalid username",
	)

	ErrInvalidPassword = errors.New(
		"invalid password",
	)

	ErrUsernameAlreadyTaken = errors.New(
		"username already taken",
	)

	ErrUsernameUnchanged = errors.New(
		"new username is identical to current username",
	)

	ErrUsernameCooldown = errors.New(
		"username change cooldown active",
	)

	ErrAccountUnavailable = errors.New(
		"account recovery service unavailable",
	)
)

// Grant represents a persisted account recovery grant.
//
// Raw grant tokens must never be persisted.
// Digest contains only the HMAC-SHA256 digest.
type Grant struct {
	ID          string
	ChallengeID string
	UserID      string
	Email       string
	Digest      []byte

	Status GrantStatus

	IssuedAt  time.Time
	ExpiresAt time.Time

	ConsumedAt     *time.Time
	ConsumedUserID string
	ExpiredAt      *time.Time
	RevokedAt      *time.Time

	UpdatedAt time.Time
}

// Account contains the minimum verified account identity
// required by the recovery flow.
type Account struct {
	ID       string
	Email    string
	Username string

	Status identity.AccountStatus

	EmailVerifiedAt time.Time

	UsernameLastChangedAt *time.Time
}

// UsernameCooldownError carries the backend-calculated
// next available username-change timestamp.
type UsernameCooldownError struct {
	NextAvailableAt time.Time
}

func (e *UsernameCooldownError) Error() string {
	return ErrUsernameCooldown.Error()
}

func (e *UsernameCooldownError) Is(target error) bool {
	return target == ErrUsernameCooldown
}
