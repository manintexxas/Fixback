package bootstrap

import (
 "fmt"
 "log/slog"

 appauth "FB/internal/application/auth"
 "FB/internal/infrastructure/email/smtp"
 "FB/internal/infrastructure/persistence/postgres"
 "FB/internal/platform/config"
 otpsecurity "FB/internal/platform/security/otp"

 "github.com/jackc/pgx/v5/pgxpool"
)

func NewOTPDeliveryWorker(
 pool *pgxpool.Pool,
 authConfig config.AuthConfig,
 settings config.RecoveryRuntimeConfig,
 logger *slog.Logger,
) (*appauth.OTPDeliveryWorker, error) {
 if pool == nil { return nil, fmt.Errorf("database pool is required") }
 if logger == nil { logger = slog.Default() }
 if err := authConfig.ValidateOTPDelivery(); err != nil { return nil, fmt.Errorf("validate OTP delivery secrets: %w", err) }
 if err := settings.Validate("development"); err != nil { return nil, fmt.Errorf("validate OTP worker settings: %w", err) }

 protector, err := otpsecurity.NewAESGCMCodeProtector(
  map[string][]byte{authConfig.OTPDeliveryEncryptionKeyID: authConfig.OTPDeliveryEncryptionKey},
  authConfig.OTPDeliveryEncryptionKeyID,
 )
 if err != nil { return nil, fmt.Errorf("initialize OTP delivery decryptor: %w", err) }
 sender, err := smtp.NewSender(smtp.Config{
  Host: settings.SMTP.Host, Port: settings.SMTP.Port,
  Username: settings.SMTP.Username, Password: settings.SMTP.Password,
  From: settings.SMTP.From, TLSMode: settings.SMTP.TLSMode,
  Timeout: settings.SMTP.Timeout, Expiry: settings.OTPCodeTTL,
 })
 if err != nil { return nil, fmt.Errorf("initialize SMTP sender: %w", err) }

 worker, err := appauth.NewOTPDeliveryWorker(
  postgres.NewOTPDeliveryRepository(pool), protector, sender,
  appauth.OTPDeliveryWorkerConfig{
   CodeTTL: settings.OTPCodeTTL, LeaseDuration: settings.DeliveryLease,
   PollInterval: settings.DeliveryPollInterval, SendTimeout: settings.DeliverySendTimeout,
   MaxAttempts: settings.DeliveryMaxAttempts, RetryBase: settings.OTPDeliveryRetryCooldown,
   RetryMax: settings.DeliveryRetryMax,
  }, logger,
 )
 if err != nil { return nil, fmt.Errorf("initialize OTP delivery worker: %w", err) }
 return worker, nil
}
