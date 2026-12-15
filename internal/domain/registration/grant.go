package registration

import (
	"errors"
	"time"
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
	ErrInvalidGrantRequest    = errors.New("invalid registration grant request")
	ErrGrantNotFound          = errors.New("registration grant not found")
	ErrGrantSourceNotVerified = errors.New("registration OTP challenge is not verified")
	ErrGrantAlreadyActive     = errors.New("an active registration grant already exists")
	ErrGrantExpired           = errors.New("registration grant expired")
	ErrGrantConsumed          = errors.New("registration grant already consumed")
	ErrGrantRevoked           = errors.New("registration grant revoked")
	ErrGrantConflict          = errors.New("registration grant state conflict")
	ErrGrantUnavailable       = errors.New("registration grant service unavailable")
)

// Grant represents the persisted registration grant.
//
// The raw grant token must never be stored in this entity.
// Digest contains only its HMAC-SHA256 digest.
type Grant struct {
	ID          string
	ChallengeID string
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
