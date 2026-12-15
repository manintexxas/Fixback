package auth

import (
	"context"
	"errors"
	"testing"
	"time"

	domainotp "FB/internal/domain/otp"
)

type resumeTestIdentity struct {
	purpose domainotp.Purpose
	email   string
	userID  string
}

type resumeTestRepository struct {
	challenges map[resumeTestIdentity]domainotp.Challenge
	created    int
}

func newResumeTestRepository() *resumeTestRepository {
	return &resumeTestRepository{
		challenges: make(map[resumeTestIdentity]domainotp.Challenge),
	}
}

func (r *resumeTestRepository) FindLatestByIdentity(
	_ context.Context,
	purpose domainotp.Purpose,
	email string,
	userID string,
) (domainotp.Challenge, bool, error) {
	challenge, ok := r.challenges[resumeTestIdentity{purpose: purpose, email: email, userID: userID}]
	return challenge, ok, nil
}

func (r *resumeTestRepository) FindByID(context.Context, string) (domainotp.Challenge, error) {
	return domainotp.Challenge{}, domainotp.ErrChallengeNotFound
}

func (r *resumeTestRepository) CreateWithInitialDelivery(
	_ context.Context,
	challenge domainotp.Challenge,
	delivery domainotp.Delivery,
) error {
	key := resumeTestIdentity{purpose: challenge.Purpose, email: challenge.Email, userID: challenge.UserID}
	challenge.LatestDeliveryKind = delivery.Kind
	challenge.LatestDeliveryStatus = delivery.Status
	r.challenges[key] = challenge
	r.created++
	return nil
}

func (r *resumeTestRepository) QueueResend(context.Context, OTPResendCommand) error {
	return errors.New("unexpected resend")
}

func (r *resumeTestRepository) MarkExpired(context.Context, string, int64, time.Time) error {
	return errors.New("unexpected expiry")
}

func (r *resumeTestRepository) RecordFailedAttempt(context.Context, string, int64, []byte, int, time.Time) (bool, error) {
	return false, errors.New("unexpected failed attempt")
}

func (r *resumeTestRepository) MarkVerified(context.Context, string, int64, []byte, time.Time) error {
	return errors.New("unexpected verification")
}

func (r *resumeTestRepository) RequeueFailedDelivery(context.Context, string, int64, time.Duration, time.Time) error {
	return errors.New("unexpected delivery retry")
}

type resumeTestCodeManager struct{}

func (resumeTestCodeManager) Generate() (string, error) { return "123456", nil }
func (resumeTestCodeManager) Digest(domainotp.Challenge, string) ([]byte, error) {
	return []byte("test-digest"), nil
}
func (resumeTestCodeManager) Matches(domainotp.Challenge, string) bool { return false }

type resumeTestProtector struct{}

func (resumeTestProtector) Encrypt(domainotp.Challenge, int64, string) (domainotp.EncryptedCode, error) {
	return domainotp.EncryptedCode{
		KeyID:      "test-key",
		Nonce:      []byte("nonce"),
		Ciphertext: []byte("ciphertext"),
	}, nil
}

func TestOTPChallengeStartOrResumeDoesNotDuplicateSameEmailAndCreatesDifferentEmailChallenge(t *testing.T) {
	repository := newResumeTestRepository()
	service, err := NewOTPChallengeService(
		repository,
		resumeTestCodeManager{},
		resumeTestProtector{},
		OTPChallengeConfig{
			CodeTTL:               5 * time.Minute,
			MaxAttempts:           5,
			ResendCooldown:        30 * time.Second,
			MaxResends:            2,
			DeliveryRetryCooldown: 30 * time.Second,
		},
		nil,
	)
	if err != nil {
		t.Fatalf("create OTP service: %v", err)
	}

	ctx := context.Background()
	first, err := service.StartOrResume(ctx, OTPChallengeIdentity{
		Purpose: domainotp.PurposeRegistration,
		Email:   "first@example.test",
	})
	if err != nil {
		t.Fatalf("start first email: %v", err)
	}

	resumed, err := service.StartOrResume(ctx, OTPChallengeIdentity{
		Purpose: domainotp.PurposeRegistration,
		Email:   "first@example.test",
	})
	if err != nil {
		t.Fatalf("resume same email: %v", err)
	}

	if resumed.ChallengeID != first.ChallengeID {
		t.Fatalf("same email returned challenge %q, want existing %q", resumed.ChallengeID, first.ChallengeID)
	}
	if repository.created != 1 {
		t.Fatalf("initial deliveries after same-email resume = %d, want 1", repository.created)
	}

	different, err := service.StartOrResume(ctx, OTPChallengeIdentity{
		Purpose: domainotp.PurposeRegistration,
		Email:   "second@example.test",
	})
	if err != nil {
		t.Fatalf("start different email: %v", err)
	}
	if different.ChallengeID == first.ChallengeID {
		t.Fatal("different email reused the first email challenge")
	}
	if repository.created != 2 {
		t.Fatalf("initial deliveries after different email = %d, want 2", repository.created)
	}
}
