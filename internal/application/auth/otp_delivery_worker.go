package auth

import (
	"context"
	"errors"
	"log/slog"
	"math"
	"net"
	"time"

	domainotp "FB/internal/domain/otp"
)

type OTPDeliveryDecryptor interface {
	Decrypt(challenge domainotp.Challenge, generation int64, encrypted domainotp.EncryptedCode) (string, error)
}

type OTPDeliveryWorkerConfig struct {
	CodeTTL time.Duration
	LeaseDuration time.Duration
	PollInterval time.Duration
	SendTimeout time.Duration
	MaxAttempts int
	RetryBase time.Duration
	RetryMax time.Duration
}

func (c OTPDeliveryWorkerConfig) Validate() error {
	if c.CodeTTL <= 0 || c.LeaseDuration <= 0 || c.PollInterval <= 0 || c.SendTimeout <= 0 ||
		c.MaxAttempts <= 0 || c.RetryBase <= 0 || c.RetryMax < c.RetryBase {
		return errors.New("invalid OTP delivery worker configuration")
	}
	if c.LeaseDuration <= c.SendTimeout {
		return errors.New("OTP delivery lease must exceed SMTP send timeout")
	}
	return nil
}

type OTPDeliveryWorker struct {
	repository OTPDeliveryWorkerRepository
	decryptor OTPDeliveryDecryptor
	sender OTPEmailSender
	config OTPDeliveryWorkerConfig
	logger *slog.Logger
	now func() time.Time
}

func NewOTPDeliveryWorker(
	repository OTPDeliveryWorkerRepository,
	decryptor OTPDeliveryDecryptor,
	sender OTPEmailSender,
	config OTPDeliveryWorkerConfig,
	logger *slog.Logger,
) (*OTPDeliveryWorker, error) {
	if repository == nil || decryptor == nil || sender == nil {
		return nil, errors.New("OTP delivery worker dependencies are required")
	}
	if err := config.Validate(); err != nil {
		return nil, err
	}
	if logger == nil {
		logger = slog.Default()
	}
	return &OTPDeliveryWorker{
		repository: repository,
		decryptor: decryptor,
		sender: sender,
		config: config,
		logger: logger,
		now: time.Now,
	}, nil
}

// Run continuously claims outbox jobs. The database lease prevents two
// worker instances from owning the same delivery at the same time.
func (w *OTPDeliveryWorker) Run(ctx context.Context) error {
	for {
		if err := ctx.Err(); err != nil {
			return err
		}
		processed, err := w.ProcessOne(ctx)
		if err != nil {
			if ctx.Err() != nil {
				return ctx.Err()
			}
			w.logger.ErrorContext(ctx, "auth.otp.worker_iteration_failed",
				"reason_code", "OTP_WORKER_ITERATION_FAILED")
			if !sleepContext(ctx, w.config.PollInterval) {
				return ctx.Err()
			}
			continue
		}
		if !processed && !sleepContext(ctx, w.config.PollInterval) {
			return ctx.Err()
		}
	}
}

// ProcessOne returns false when no queued or lease-expired delivery exists.
// It is exposed for deterministic worker tests.
func (w *OTPDeliveryWorker) ProcessOne(ctx context.Context) (bool, error) {
	now := w.now().UTC()
	job, claimed, err := w.repository.ClaimNextDelivery(ctx, now, w.config.LeaseDuration)
	if err != nil || !claimed {
		return claimed, err
	}

	challenge := domainotp.Challenge{
		ID: job.ChallengeID,
		Purpose: job.Purpose,
		Email: job.Email,
		UserID: job.UserID,
		CodeGeneration: job.Generation,
	}
	code, err := w.decryptor.Decrypt(challenge, job.Generation, job.EncryptedCode)
	if err != nil {
		return true, w.failClaim(ctx, job, "OTP_PAYLOAD_DECRYPT_FAILED")
	}

	active, err := w.repository.IsDeliveryClaimActive(ctx, job.ID, job.LeaseToken)
	if err != nil {
		return true, err
	}
	if !active {
		w.logger.WarnContext(ctx, "auth.otp.delivery_claim_invalidated",
			"delivery_id", job.ID)
		return true, nil
	}

	sendCtx, cancel := context.WithTimeout(ctx, w.config.SendTimeout)
	sendErr := w.sender.SendOTP(sendCtx, job.Email, job.Purpose, code)
	cancel()

	if sendErr != nil {
		if isTemporaryOTPDeliveryError(sendErr) && job.AttemptCount < w.config.MaxAttempts {
			retryAt := w.now().UTC().Add(w.retryDelay(job.AttemptCount))
			err := w.repository.RetryDelivery(ctx, domainotp.DeliveryRetry{
				DeliveryID: job.ID,
				LeaseToken: job.LeaseToken,
				AvailableAt: retryAt,
				ReasonCode: "SMTP_TEMPORARY_FAILURE",
			})
			if err != nil {
				return true, err
			}
			w.logger.WarnContext(ctx, "auth.otp.delivery_retry_scheduled",
				"delivery_id", job.ID,
				"attempt", job.AttemptCount,
			)
			return true, nil
		}
		return true, w.failClaim(ctx, job, "SMTP_DELIVERY_FAILED")
	}

	sentAt := w.now().UTC()
	if err := w.repository.CompleteDelivery(ctx, domainotp.DeliveryCompletion{
		DeliveryID: job.ID,
		LeaseToken: job.LeaseToken,
		SentAt: sentAt,
		ExpiresAt: sentAt.Add(w.config.CodeTTL),
	}); err != nil {
		if errors.Is(err, domainotp.ErrDeliveryLeaseConflict) {
			w.logger.WarnContext(ctx, "auth.otp.delivery_completion_lease_lost",
				"delivery_id", job.ID)
			return true, nil
		}
		return true, err
	}

	w.logger.InfoContext(ctx, "auth.otp.delivery_sent",
		"delivery_id", job.ID,
		"purpose", job.Purpose,
		"attempt", job.AttemptCount,
	)
	return true, nil
}

func (w *OTPDeliveryWorker) failClaim(ctx context.Context, job domainotp.DeliveryJob, reason string) error {
	err := w.repository.FailDelivery(ctx, domainotp.DeliveryFailure{
		DeliveryID: job.ID,
		LeaseToken: job.LeaseToken,
		FailedAt: w.now().UTC(),
		ReasonCode: reason,
	})
	if errors.Is(err, domainotp.ErrDeliveryLeaseConflict) {
		w.logger.WarnContext(ctx, "auth.otp.delivery_failure_lease_lost", "delivery_id", job.ID)
		return nil
	}
	return err
}

func (w *OTPDeliveryWorker) retryDelay(attempt int) time.Duration {
	exponent := math.Max(0, float64(attempt-1))
	delay := float64(w.config.RetryBase) * math.Pow(2, exponent)
	if delay > float64(w.config.RetryMax) {
		return w.config.RetryMax
	}
	return time.Duration(delay)
}

func isTemporaryOTPDeliveryError(err error) bool {
	var temporary interface{ Temporary() bool }
	if errors.As(err, &temporary) {
		return temporary.Temporary()
	}
	var networkError net.Error
	if errors.As(err, &networkError) {
		return true
	}
	// Unknown validation/configuration errors are permanent. Retry only
	// errors explicitly classified by the transport or a net.Error.
	return false
}

func sleepContext(ctx context.Context, duration time.Duration) bool {
	timer := time.NewTimer(duration)
	defer timer.Stop()
	select {
	case <-ctx.Done():
		return false
	case <-timer.C:
		return true
	}
}
