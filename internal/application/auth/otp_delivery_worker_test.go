package auth

import (
	"context"
		"testing"
	"time"

	domainotp "FB/internal/domain/otp"
)

type deliveryWorkerRepositoryStub struct {
	job           domainotp.DeliveryJob
	claimed       bool
	claimActive   bool
	claimActiveErr error
	claimErr      error
	completion    *domainotp.DeliveryCompletion
	completionErr error
	retry         *domainotp.DeliveryRetry
	retryErr      error
	failure       *domainotp.DeliveryFailure
	failureErr    error
}

func (r *deliveryWorkerRepositoryStub) IsDeliveryClaimActive(
	_ context.Context,
	_ string,
	_ string,
) (bool, error) {
	return r.claimActive, r.claimActiveErr
}

func (r *deliveryWorkerRepositoryStub) ClaimNextDelivery(
	_ context.Context, _ time.Time, _ time.Duration,
) (domainotp.DeliveryJob, bool, error) {
	return r.job, r.claimed, r.claimErr
}
func (r *deliveryWorkerRepositoryStub) CompleteDelivery(
	_ context.Context, value domainotp.DeliveryCompletion,
) error {
	r.completion = &value
	return r.completionErr
}
func (r *deliveryWorkerRepositoryStub) RetryDelivery(
	_ context.Context, value domainotp.DeliveryRetry,
) error {
	r.retry = &value
	return r.retryErr
}
func (r *deliveryWorkerRepositoryStub) FailDelivery(
	_ context.Context, value domainotp.DeliveryFailure,
) error {
	r.failure = &value
	return r.failureErr
}

type deliveryDecryptorStub struct {
	code string
	err  error
}
func (d deliveryDecryptorStub) Decrypt(
	_ domainotp.Challenge, _ int64, _ domainotp.EncryptedCode,
) (string, error) {
	return d.code, d.err
}

type deliverySenderStub struct {
	email   string
	purpose domainotp.Purpose
	code    string
	err     error
	calls   int
}
func (s *deliverySenderStub) SendOTP(
	_ context.Context, email string, purpose domainotp.Purpose, code string,
) error {
	s.calls++
	s.email, s.purpose, s.code = email, purpose, code
	return s.err
}

type temporaryDeliveryError struct{}
func (temporaryDeliveryError) Error() string   { return "temporary delivery error" }
func (temporaryDeliveryError) Temporary() bool { return true }

type permanentDeliveryError struct{}
func (permanentDeliveryError) Error() string   { return "permanent delivery error" }
func (permanentDeliveryError) Temporary() bool { return false }

func newDeliveryWorkerForTest(
	t *testing.T,
	repository *deliveryWorkerRepositoryStub,
	sender *deliverySenderStub,
	maxAttempts int,
) *OTPDeliveryWorker {
	t.Helper()
	worker, err := NewOTPDeliveryWorker(
		repository,
		deliveryDecryptorStub{code: "123456"},
		sender,
		OTPDeliveryWorkerConfig{
			CodeTTL: 5 * time.Minute, LeaseDuration: 45 * time.Second,
			PollInterval: time.Second, SendTimeout: 5 * time.Second,
			MaxAttempts: maxAttempts, RetryBase: 10 * time.Second,
			RetryMax: 5 * time.Minute,
		},
		nil,
	)
	if err != nil { t.Fatalf("NewOTPDeliveryWorker() error = %v", err) }
	return worker
}

func deliveryJob(id string, purpose domainotp.Purpose) domainotp.DeliveryJob {
	return domainotp.DeliveryJob{
		ID: id, ChallengeID: "00000000-0000-4000-8000-000000000001",
		Purpose: purpose, Email: "user@example.test", UserID: "00000000-0000-4000-8000-000000000002",
		Generation: 1, AttemptCount: 1, LeaseToken: "lease-token",
		EncryptedCode: domainotp.EncryptedCode{
			KeyID: "test-key", Nonce: []byte{1}, Ciphertext: []byte{2},
		},
	}
}

func TestOTPDeliveryWorkerProcessOneCompletesAcceptedDelivery(t *testing.T) {
	now := time.Date(2026, time.December, 16, 10, 0, 0, 0, time.UTC)
	repository := &deliveryWorkerRepositoryStub{claimed: true, claimActive: true, job: deliveryJob("delivery-1", domainotp.PurposeAccountRecovery)}
	sender := &deliverySenderStub{}
	worker := newDeliveryWorkerForTest(t, repository, sender, 3)
	worker.now = func() time.Time { return now }

	processed, err := worker.ProcessOne(context.Background())
	if err != nil { t.Fatalf("ProcessOne() error = %v", err) }
	if !processed { t.Fatal("ProcessOne() processed = false, want true") }
	if sender.calls != 1 { t.Fatalf("SMTP calls = %d, want 1", sender.calls) }
	if sender.email != "user@example.test" || sender.purpose != domainotp.PurposeAccountRecovery || sender.code != "123456" {
		t.Fatalf("unexpected SMTP payload: email=%q purpose=%q code=%q", sender.email, sender.purpose, sender.code)
	}
	if repository.completion == nil { t.Fatal("CompleteDelivery was not called") }
	if !repository.completion.SentAt.Equal(now) { t.Fatalf("SentAt = %v, want %v", repository.completion.SentAt, now) }
	if !repository.completion.ExpiresAt.Equal(now.Add(5*time.Minute)) {
		t.Fatalf("ExpiresAt = %v, want %v", repository.completion.ExpiresAt, now.Add(5*time.Minute))
	}
	if repository.retry != nil || repository.failure != nil { t.Fatal("successful delivery must not retry or fail") }
}

func TestOTPDeliveryWorkerProcessOneSchedulesTemporaryFailureRetry(t *testing.T) {
	now := time.Date(2026, time.December, 16, 10, 0, 0, 0, time.UTC)
	repository := &deliveryWorkerRepositoryStub{claimed: true, claimActive: true, job: deliveryJob("delivery-2", domainotp.PurposeRegistration)}
	sender := &deliverySenderStub{err: temporaryDeliveryError{}}
	worker := newDeliveryWorkerForTest(t, repository, sender, 3)
	worker.now = func() time.Time { return now }

	processed, err := worker.ProcessOne(context.Background())
	if err != nil { t.Fatalf("ProcessOne() error = %v", err) }
	if !processed { t.Fatal("ProcessOne() processed = false, want true") }
	if repository.retry == nil { t.Fatal("RetryDelivery was not called") }
	if !repository.retry.AvailableAt.Equal(now.Add(10*time.Second)) {
		t.Fatalf("retry time = %v, want %v", repository.retry.AvailableAt, now.Add(10*time.Second))
	}
	if repository.retry.ReasonCode != "SMTP_TEMPORARY_FAILURE" { t.Fatalf("retry reason = %q", repository.retry.ReasonCode) }
	if repository.failure != nil || repository.completion != nil { t.Fatal("temporary failure must schedule retry only") }
}

func TestOTPDeliveryWorkerProcessOneFailsPermanentDelivery(t *testing.T) {
	repository := &deliveryWorkerRepositoryStub{claimed: true, claimActive: true, job: deliveryJob("delivery-3", domainotp.PurposeAccountRecovery)}
	sender := &deliverySenderStub{err: permanentDeliveryError{}}
	worker := newDeliveryWorkerForTest(t, repository, sender, 3)

	processed, err := worker.ProcessOne(context.Background())
	if err != nil { t.Fatalf("ProcessOne() error = %v", err) }
	if !processed { t.Fatal("ProcessOne() processed = false, want true") }
	if repository.failure == nil { t.Fatal("FailDelivery was not called") }
	if repository.failure.ReasonCode != "SMTP_DELIVERY_FAILED" { t.Fatalf("failure reason = %q", repository.failure.ReasonCode) }
	if repository.retry != nil || repository.completion != nil { t.Fatal("permanent failure must not retry or complete") }
}

func TestOTPDeliveryWorkerProcessOneIgnoresLostLeaseOnCompletion(t *testing.T) {
	repository := &deliveryWorkerRepositoryStub{
		claimed: true, claimActive: true, job: deliveryJob("delivery-4", domainotp.PurposeAccountRecovery),
		completionErr: domainotp.ErrDeliveryLeaseConflict,
	}
	sender := &deliverySenderStub{}
	worker := newDeliveryWorkerForTest(t, repository, sender, 3)

	processed, err := worker.ProcessOne(context.Background())
	if err != nil { t.Fatalf("ProcessOne() error = %v, want nil for lost lease", err) }
	if !processed { t.Fatal("ProcessOne() processed = false, want true") }
	if sender.calls != 1 { t.Fatalf("SMTP calls = %d, want 1", sender.calls) }
}

func TestOTPDeliveryWorkerProcessOneDoesNotSendAfterLeaseWasInvalidated(t *testing.T) {
	repository := &deliveryWorkerRepositoryStub{
		claimed: true,
		claimActive: false,
		job: deliveryJob("delivery-invalidated", domainotp.PurposeAccountRecovery),
	}
	sender := &deliverySenderStub{}
	worker := newDeliveryWorkerForTest(t, repository, sender, 3)

	processed, err := worker.ProcessOne(context.Background())
	if err != nil {
		t.Fatalf("ProcessOne() error = %v", err)
	}
	if !processed {
		t.Fatal("ProcessOne() processed = false, want true")
	}
	if sender.calls != 0 {
		t.Fatalf("SMTP calls = %d, want 0 for invalidated lease", sender.calls)
	}
	if repository.completion != nil || repository.failure != nil || repository.retry != nil {
		t.Fatal("invalidated lease must not be completed, failed, or retried by stale worker")
	}
}
