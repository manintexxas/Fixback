package otp

import "time"

type EncryptedCode struct {
	KeyID      string
	Nonce      []byte
	Ciphertext []byte
}

type Delivery struct {
	ID          string
	ChallengeID string

	Kind       DeliveryKind
	Status     DeliveryStatus
	Generation int64

	// State observed when this delivery was queued.
	ExpectedStatus     Status
	ExpectedGeneration int64
	ExpectedDigest     []byte

	// The digest becomes active on the challenge only after
	// successful SMTP acceptance.
	CodeDigest    []byte
	EncryptedCode EncryptedCode

	AttemptCount int
	AvailableAt  time.Time
	CreatedAt    time.Time
	UpdatedAt    time.Time
}

type DeliveryJob struct {
	ID          string
	ChallengeID string

	Kind    DeliveryKind
	Purpose Purpose

	Email  string
	UserID string

	Generation         int64
	ExpectedStatus     Status
	ExpectedGeneration int64
	ExpectedDigest     []byte

	CodeDigest    []byte
	EncryptedCode EncryptedCode

	AttemptCount int
	LeaseToken   string
	LockedUntil  time.Time
}

// Delivery completion must be atomic:
//   1. Validate the worker lease.
//   2. Validate the challenge's expected state.
//   3. Activate the delivered digest.
//   4. Update generation/resend counters when applicable.
//   5. Set last_sent_at and expires_at from SMTP acceptance time.
//   6. Mark the outbox record SENT.
type DeliveryCompletion struct {
	DeliveryID string
	LeaseToken string
	SentAt     time.Time
	ExpiresAt  time.Time
}

type DeliveryRetry struct {
	DeliveryID  string
	LeaseToken  string
	AvailableAt time.Time
	ReasonCode  string
}

type DeliveryFailure struct {
	DeliveryID string
	LeaseToken string
	FailedAt   time.Time
	ReasonCode string
}
