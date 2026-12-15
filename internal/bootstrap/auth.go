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
	"FB/internal/platform/security/password"
	"FB/internal/platform/security/token"
	authhandler "FB/internal/transport/http/handler"

	"github.com/jackc/pgx/v5/pgxpool"
)

type AuthModule struct {
	Handler *authhandler.AuthHandler
	Metrics *observability.AuthRequestMetrics
}

func NewAuthModule(
	pool *pgxpool.Pool,
	authConfig config.AuthConfig,
	rateLimitSettings config.LoginRateLimitConfig,
	requestTimeout time.Duration,
	logger *slog.Logger,
) (*AuthModule, error) {
	if pool == nil {
		return nil, errors.New("database pool is required")
	}

	if logger == nil {
		logger = slog.Default()
	}

	if err := authConfig.Validate(); err != nil {
		return nil, fmt.Errorf("validate authentication config: %w", err)
	}

	if err := rateLimitSettings.Validate(); err != nil {
		return nil, fmt.Errorf("validate login rate limit config: %w", err)
	}

	if requestTimeout <= 0 {
		return nil, errors.New("authentication request timeout must be positive")
	}

	usernameValidator, err := sanitizer.NewUsernameValidator()
	if err != nil {
		return nil, fmt.Errorf(
			"initialize username validator: %w",
			err,
		)
	}

	passwordValidator, err := sanitizer.NewPasswordValidator()
	if err != nil {
		return nil, fmt.Errorf(
			"initialize password validator: %w",
			err,
		)
	}

	authMetrics := observability.NewAuthMetrics()
	loginMetrics := observability.NewLoginMetricsAdapter(authMetrics)
	requestMetrics := observability.NewAuthRequestMetrics(authMetrics)

	loginService, err := appauth.NewLoginService(
		postgres.NewAuthRepository(pool),
		password.NewArgon2id(),
		usernameValidator,
		passwordValidator,
		logger,
		loginMetrics,
	)
	if err != nil {
		return nil, fmt.Errorf("initialize login service: %w", err)
	}

	rateLimiterConfig := appauth.LoginRateLimitConfig{
		PairLimit:    rateLimitSettings.PairLimit,
		PairWindow:   rateLimitSettings.PairWindow,
		PairCooldown: rateLimitSettings.PairCooldown,

		IPLimit:        rateLimitSettings.IPLimit,
		IPWindow:       rateLimitSettings.IPWindow,
		IPBaseCooldown: rateLimitSettings.IPBaseCooldown,
		IPMaxCooldown:  rateLimitSettings.IPMaxCooldown,

		IPEscalationReset: rateLimitSettings.IPEscalationReset,

		CleanupInterval: rateLimitSettings.CleanupInterval,
		MaxEntries:      rateLimitSettings.MaxEntries,
	}

	loginRateLimiter, err := appauth.NewInMemoryLoginRateLimiter(
		rateLimiterConfig,
		logger,
		authMetrics,
	)
	if err != nil {
		return nil, fmt.Errorf("initialize login rate limiter: %w", err)
	}

	accessTokens, err := token.NewJWTManager(
		authConfig.JWTSigningKey,
		"fixback",
		"fixback-user-api",
	)
	if err != nil {
		return nil, fmt.Errorf(
			"initialize access token manager: %w",
			err,
		)
	}

	refreshTokens, err := token.NewRefreshTokenManager(
		authConfig.RefreshTokenPepper,
	)
	if err != nil {
		return nil, fmt.Errorf(
			"initialize refresh token manager: %w",
			err,
		)
	}

	sessionService, err := appauth.NewSessionService(
		postgres.NewSessionRepository(pool),
		accessTokens,
		refreshTokens,
		logger,
	)
	if err != nil {
		return nil, fmt.Errorf(
			"initialize session service: %w",
			err,
		)
	}

	authHandler, err := authhandler.NewAuthHandler(
		loginService,
		sessionService,
		accessTokens,
		loginRateLimiter,
		requestMetrics,
		logger,
		requestTimeout,
	)
	if err != nil {
		return nil, fmt.Errorf(
			"initialize authentication handler: %w",
			err,
		)
	}

	return &AuthModule{
		Handler: authHandler,
		Metrics: requestMetrics,
	}, nil
}
