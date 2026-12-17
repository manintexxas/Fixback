package bootstrap

import (
 "errors"
 "fmt"
 "log/slog"
 "time"

 appauth "FB/internal/application/auth"
 "FB/internal/infrastructure/persistence/postgres"
 "FB/internal/platform/config"
 "FB/internal/platform/observability"
 "FB/internal/platform/sanitizer"
 recoverysecurity "FB/internal/platform/security/accountrecoverygrant"
	registrationsecurity "FB/internal/platform/security/registrationgrant"
 otpsecurity "FB/internal/platform/security/otp"
 "FB/internal/platform/security/password"
 "FB/internal/platform/security/token"
 authhandler "FB/internal/transport/http/handler"

 "github.com/jackc/pgx/v5/pgxpool"
)

type AuthModule struct {
 Handler *authhandler.AuthHandler
 RecoveryHandler *authhandler.RecoveryHandler
 RegistrationHandler *authhandler.RegistrationHandler
 ProfileHandler *authhandler.ProfileHandler
 AccountSettingsHandler *authhandler.AccountSettingsHandler
 Metrics *observability.AuthRequestMetrics
}

func NewAuthModule(
 pool *pgxpool.Pool,
 authConfig config.AuthConfig,
 rateLimitSettings config.LoginRateLimitConfig,
 recoverySettings config.RecoveryRuntimeConfig,
 requestTimeout time.Duration,
 logger *slog.Logger,
) (*AuthModule, error) {
 if pool == nil { return nil, errors.New("database pool is required") }
 if logger == nil { logger = slog.Default() }
 if err := authConfig.ValidateRecovery(); err != nil { return nil, fmt.Errorf("validate recovery authentication secrets: %w", err) }
 if err := rateLimitSettings.Validate(); err != nil { return nil, fmt.Errorf("validate login rate limit config: %w", err) }
 if err := recoverySettings.Validate("development"); err != nil { return nil, fmt.Errorf("validate recovery runtime config: %w", err) }
 if requestTimeout <= 0 { return nil, errors.New("authentication request timeout must be positive") }

 usernameValidator, err := sanitizer.NewUsernameValidator()
 if err != nil { return nil, fmt.Errorf("initialize username validator: %w", err) }
 passwordValidator, err := sanitizer.NewPasswordValidator()
 if err != nil { return nil, fmt.Errorf("initialize password validator: %w", err) }

 authMetrics := observability.NewAuthMetrics()
 loginMetrics := observability.NewLoginMetricsAdapter(authMetrics)
 requestMetrics := observability.NewAuthRequestMetrics(authMetrics)

 loginService, err := appauth.NewLoginService(
  postgres.NewAuthRepository(pool), password.NewArgon2id(),
  usernameValidator, passwordValidator, logger, loginMetrics,
 )
 if err != nil { return nil, fmt.Errorf("initialize login service: %w", err) }

 rateLimiterConfig := appauth.LoginRateLimitConfig{
  PairLimit: rateLimitSettings.PairLimit, PairWindow: rateLimitSettings.PairWindow,
  PairCooldown: rateLimitSettings.PairCooldown, IPLimit: rateLimitSettings.IPLimit,
  IPWindow: rateLimitSettings.IPWindow, IPBaseCooldown: rateLimitSettings.IPBaseCooldown,
  IPMaxCooldown: rateLimitSettings.IPMaxCooldown, IPEscalationReset: rateLimitSettings.IPEscalationReset,
  CleanupInterval: rateLimitSettings.CleanupInterval, MaxEntries: rateLimitSettings.MaxEntries,
 }
 loginRateLimiter, err := appauth.NewInMemoryLoginRateLimiter(rateLimiterConfig, logger, authMetrics)
 if err != nil { return nil, fmt.Errorf("initialize login rate limiter: %w", err) }

 accessTokens, err := token.NewJWTManager(authConfig.JWTSigningKey, "fixback", "fixback-user-api")
 if err != nil { return nil, fmt.Errorf("initialize access token manager: %w", err) }
 refreshTokens, err := token.NewRefreshTokenManager(authConfig.RefreshTokenPepper)
 if err != nil { return nil, fmt.Errorf("initialize refresh token manager: %w", err) }
 sessionService, err := appauth.NewSessionService(
  postgres.NewSessionRepository(pool), accessTokens, refreshTokens, logger,
  appauth.SessionLifetimeConfig{
   StandardRefreshTTL: recoverySettings.SessionTTL,
   RememberMeRefreshTTL: recoverySettings.RememberMeSessionTTL,
  },
 )
 if err != nil { return nil, fmt.Errorf("initialize session service: %w", err) }

 authHandler, err := authhandler.NewAuthHandler(
  loginService, sessionService, accessTokens, loginRateLimiter,
  requestMetrics, logger, requestTimeout,
 )
 if err != nil { return nil, fmt.Errorf("initialize authentication handler: %w", err) }

 otpCodes, err := otpsecurity.NewHMACCodeManager(authConfig.OTPHMACKey)
 if err != nil { return nil, fmt.Errorf("initialize OTP code manager: %w", err) }
 otpProtector, err := otpsecurity.NewAESGCMCodeProtector(
  map[string][]byte{authConfig.OTPDeliveryEncryptionKeyID: authConfig.OTPDeliveryEncryptionKey},
  authConfig.OTPDeliveryEncryptionKeyID,
 )
 if err != nil { return nil, fmt.Errorf("initialize OTP delivery protector: %w", err) }
 otpService, err := appauth.NewOTPChallengeService(
  postgres.NewOTPChallengeRepository(pool), otpCodes, otpProtector,
  appauth.OTPChallengeConfig{
   CodeTTL: recoverySettings.OTPCodeTTL, MaxAttempts: recoverySettings.OTPMaxAttempts,
   ResendCooldown: recoverySettings.OTPResendCooldown, MaxResends: recoverySettings.OTPMaxResends,
   DeliveryRetryCooldown: recoverySettings.OTPDeliveryRetryCooldown,
   VerificationLockCooldown: recoverySettings.OTPVerificationLockCooldown,
  }, logger,
 )
 if err != nil { return nil, fmt.Errorf("initialize OTP challenge service: %w", err) }

 grantTokens, err := recoverysecurity.NewHMACTokenManager(authConfig.AccountRecoveryGrantHMACKey)
 if err != nil { return nil, fmt.Errorf("initialize recovery grant token manager: %w", err) }
 grantService, err := appauth.NewAccountRecoveryGrantService(
  postgres.NewAccountRecoveryGrantRepository(pool), grantTokens,
  appauth.AccountRecoveryGrantConfig{TTL: recoverySettings.RecoveryGrantTTL}, logger,
 )
 if err != nil { return nil, fmt.Errorf("initialize account recovery grant service: %w", err) }
 recoveryService, err := appauth.NewRecoveryAccountService(
  postgres.NewRecoveryAccountRepository(pool), otpService, grantService,
  usernameValidator, passwordValidator, password.NewArgon2id(), logger,
 )
 if err != nil { return nil, fmt.Errorf("initialize account recovery service: %w", err) }
 recoveryHandler, err := authhandler.NewRecoveryHandler(recoveryService, logger, requestTimeout)
 if err != nil { return nil, fmt.Errorf("initialize account recovery handler: %w", err) }

 registrationTokens, err := registrationsecurity.NewHMACTokenManager(authConfig.RegistrationGrantHMACKey)
 if err != nil { return nil, fmt.Errorf("initialize registration grant token manager: %w", err) }
 registrationGrantService, err := appauth.NewRegistrationGrantService(
  postgres.NewRegistrationGrantRepository(pool), registrationTokens,
  appauth.RegistrationGrantConfig{TTL: recoverySettings.RegistrationGrantTTL}, logger,
 )
 if err != nil { return nil, fmt.Errorf("initialize registration grant service: %w", err) }

 registrationRepository := postgres.NewRegistrationRepository(pool)
 registrationService, err := appauth.NewRegistrationService(
  registrationRepository, registrationGrantService, password.NewArgon2id(),
  usernameValidator, passwordValidator, logger,
 )
 if err != nil { return nil, fmt.Errorf("initialize registration account service: %w", err) }
 registrationFlowService, err := appauth.NewRegistrationFlowService(
  registrationRepository, otpService, registrationGrantService, registrationService, logger,
 )
 if err != nil { return nil, fmt.Errorf("initialize registration workflow: %w", err) }
 registrationHandler, err := authhandler.NewRegistrationHandler(
  registrationFlowService, sessionService, logger, requestTimeout,
 )
 if err != nil { return nil, fmt.Errorf("initialize registration handler: %w", err) }

 profileRepository := postgres.NewProfileRepository(pool)
 profileHandler, err := authhandler.NewProfileHandler(
  profileRepository,
  accessTokens,
  logger,
 )
 if err != nil {
  return nil, fmt.Errorf("initialize profile handler: %w", err)
 }

 accountSettingsService, err := appauth.NewAccountSettingsService(
  postgres.NewAccountSettingsRepository(pool),
  usernameValidator,
  passwordValidator,
  password.NewArgon2id(),
  logger,
 )
 if err != nil { return nil, fmt.Errorf("initialize account settings service: %w", err) }

 accountSettingsHandler, err := authhandler.NewAccountSettingsHandler(
  accountSettingsService,
  accessTokens,
  logger,
  requestTimeout,
 )
 if err != nil { return nil, fmt.Errorf("initialize account settings handler: %w", err) }

 return &AuthModule{
  Handler: authHandler,
  RecoveryHandler: recoveryHandler,
  RegistrationHandler: registrationHandler,
  ProfileHandler: profileHandler,
  AccountSettingsHandler: accountSettingsHandler,
  Metrics: requestMetrics,
 }, nil
}
