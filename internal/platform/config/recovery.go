package config

import (
 "errors"
 "fmt"
 "net/mail"
 "os"
 "strings"
 "time"
)

type RecoveryRuntimeConfig struct {
 OTPCodeTTL time.Duration
 OTPMaxAttempts int
 OTPResendCooldown time.Duration
 OTPMaxResends int
 OTPDeliveryRetryCooldown time.Duration
 OTPVerificationLockCooldown time.Duration
 RecoveryGrantTTL time.Duration
 RegistrationGrantTTL time.Duration
 SessionTTL time.Duration
 RememberMeSessionTTL time.Duration
 DeliveryLease time.Duration
 DeliveryMaxAttempts int
 DeliveryPollInterval time.Duration
 DeliverySendTimeout time.Duration
 DeliveryRetryMax time.Duration
 SMTP SMTPConfig
}

type SMTPConfig struct {
 Host string
 Port int
 Username string
 Password string
 From string
 TLSMode string
 Timeout time.Duration
}

func LoadRecoveryRuntimeConfig(environment string) (RecoveryRuntimeConfig, error) {
 cfg := RecoveryRuntimeConfig{
  OTPCodeTTL: 5*time.Minute,
  OTPMaxAttempts: 5,
  OTPResendCooldown: 30*time.Second,
  OTPMaxResends: 2,
  OTPDeliveryRetryCooldown: 30*time.Second,
  OTPVerificationLockCooldown: 60*time.Second,
  RecoveryGrantTTL: 10*time.Minute,
  RegistrationGrantTTL: 10*time.Minute,
  SessionTTL: 24*time.Hour,
  RememberMeSessionTTL: 30*24*time.Hour,
  DeliveryLease: 45*time.Second,
  DeliveryMaxAttempts: 5,
  DeliveryPollInterval: time.Second,
  DeliverySendTimeout: 10*time.Second,
  DeliveryRetryMax: 5*time.Minute,
  SMTP: SMTPConfig{
   Host: strings.TrimSpace(os.Getenv("SMTP_HOST")),
   Port: 587,
   Username: strings.TrimSpace(os.Getenv("SMTP_USERNAME")),
   Password: os.Getenv("SMTP_PASSWORD"),
   From: strings.TrimSpace(os.Getenv("SMTP_FROM")),
   TLSMode: strings.ToLower(getEnv("SMTP_TLS_MODE", "starttls")),
  },
 }

 var err error
 if cfg.OTPCodeTTL, err = getEnvDuration("AUTH_OTP_CODE_TTL", cfg.OTPCodeTTL); err != nil { return RecoveryRuntimeConfig{}, err }
 if cfg.OTPMaxAttempts, err = getEnvInt("AUTH_OTP_MAX_ATTEMPTS", cfg.OTPMaxAttempts); err != nil { return RecoveryRuntimeConfig{}, err }
 if cfg.OTPResendCooldown, err = getEnvDuration("AUTH_OTP_RESEND_COOLDOWN", cfg.OTPResendCooldown); err != nil { return RecoveryRuntimeConfig{}, err }
 if cfg.OTPMaxResends, err = getEnvInt("AUTH_OTP_MAX_RESENDS", cfg.OTPMaxResends); err != nil { return RecoveryRuntimeConfig{}, err }
 if cfg.OTPDeliveryRetryCooldown, err = getEnvDuration("AUTH_OTP_DELIVERY_RETRY_COOLDOWN", cfg.OTPDeliveryRetryCooldown); err != nil { return RecoveryRuntimeConfig{}, err }
 if cfg.OTPVerificationLockCooldown, err = getEnvDuration("AUTH_OTP_VERIFICATION_LOCK_COOLDOWN", cfg.OTPVerificationLockCooldown); err != nil { return RecoveryRuntimeConfig{}, err }
 if cfg.RecoveryGrantTTL, err = getEnvDuration("AUTH_RECOVERY_GRANT_TTL", cfg.RecoveryGrantTTL); err != nil { return RecoveryRuntimeConfig{}, err }
 if cfg.RegistrationGrantTTL, err = getEnvDuration("AUTH_REGISTRATION_GRANT_TTL", cfg.RegistrationGrantTTL); err != nil { return RecoveryRuntimeConfig{}, err }
 if cfg.SessionTTL, err = getEnvDuration("AUTH_SESSION_TTL", cfg.SessionTTL); err != nil { return RecoveryRuntimeConfig{}, err }
 if cfg.RememberMeSessionTTL, err = getEnvDuration("AUTH_REMEMBER_ME_SESSION_TTL", cfg.RememberMeSessionTTL); err != nil { return RecoveryRuntimeConfig{}, err }
 if cfg.DeliveryLease, err = getEnvDuration("AUTH_OTP_DELIVERY_LEASE", cfg.DeliveryLease); err != nil { return RecoveryRuntimeConfig{}, err }
 if cfg.DeliveryMaxAttempts, err = getEnvInt("AUTH_OTP_DELIVERY_MAX_ATTEMPTS", cfg.DeliveryMaxAttempts); err != nil { return RecoveryRuntimeConfig{}, err }
 if cfg.DeliveryPollInterval, err = getEnvDuration("AUTH_OTP_DELIVERY_POLL_INTERVAL", cfg.DeliveryPollInterval); err != nil { return RecoveryRuntimeConfig{}, err }
 if cfg.DeliverySendTimeout, err = getEnvDuration("SMTP_TIMEOUT", cfg.DeliverySendTimeout); err != nil { return RecoveryRuntimeConfig{}, err }
 if cfg.DeliveryRetryMax, err = getEnvDuration("AUTH_OTP_DELIVERY_RETRY_MAX", cfg.DeliveryRetryMax); err != nil { return RecoveryRuntimeConfig{}, err }
 if cfg.SMTP.Port, err = getEnvInt("SMTP_PORT", cfg.SMTP.Port); err != nil { return RecoveryRuntimeConfig{}, err }
 cfg.SMTP.Timeout = cfg.DeliverySendTimeout

 if err := cfg.Validate(environment); err != nil { return RecoveryRuntimeConfig{}, fmt.Errorf("invalid recovery runtime configuration: %w", err) }
 return cfg, nil
}

func (c RecoveryRuntimeConfig) Validate(environment string) error {
 if c.OTPCodeTTL <= 0 || c.OTPMaxAttempts <= 0 || c.OTPResendCooldown <= 0 || c.OTPMaxResends < 0 ||
  c.OTPDeliveryRetryCooldown <= 0 || c.OTPVerificationLockCooldown <= 0 ||
  c.RecoveryGrantTTL <= 0 || c.RegistrationGrantTTL <= 0 ||
  c.SessionTTL <= 0 || c.RememberMeSessionTTL <= c.SessionTTL {
  return errors.New("OTP and recovery lifetimes/limits are invalid")
 }
 if c.DeliveryLease <= c.DeliverySendTimeout || c.DeliveryMaxAttempts <= 0 ||
  c.DeliveryPollInterval <= 0 || c.DeliverySendTimeout <= 0 || c.DeliveryRetryMax < c.OTPDeliveryRetryCooldown {
  return errors.New("OTP delivery worker timings or limits are invalid")
 }
 if strings.TrimSpace(c.SMTP.Host) == "" || c.SMTP.Port < 1 || c.SMTP.Port > 65535 {
  return errors.New("SMTP_HOST and a valid SMTP_PORT are required")
 }
 address, err := mail.ParseAddress(c.SMTP.From)
 if err != nil || address.Address != c.SMTP.From { return errors.New("SMTP_FROM must be a valid email address") }
 if c.SMTP.Username != "" && c.SMTP.Password == "" { return errors.New("SMTP_PASSWORD is required when SMTP_USERNAME is configured") }
 switch strings.ToLower(c.SMTP.TLSMode) {
 case "starttls", "implicit":
 case "none":
  if environment == "production" { return errors.New("SMTP_TLS_MODE=none is not allowed in production") }
 default:
  return errors.New("SMTP_TLS_MODE must be starttls, implicit, or none")
 }
 return nil
}
