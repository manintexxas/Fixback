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

	ExpectedStatus     Status
	ExpectedGeneration int64
	ExpectedCodeDigest []byte

	CodeDigest    []byte
	EncryptedCode EncryptedCode

	AttemptCount int
	AvailableAt  time.Time
	CreatedAt    time.Time
	UpdatedAt    time.Time

	LockedUntil   time.Time
	LeaseToken    string
	LastErrorCode string

	SentAt   time.Time
	FailedAt time.Time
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
	ExpectedCodeDigest []byte

	CodeDigest    []byte
	EncryptedCode EncryptedCode

	AttemptCount int
	LeaseToken   string
	LockedUntil  time.Time
}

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
