package bootstrap

import (
	"fmt"

	"FB/internal/application/auth"
	"FB/internal/infrastructure/persistence/postgres"
	"FB/internal/platform/logger"
	"FB/internal/platform/observability"
	"FB/internal/platform/sanitizer"
	"FB/internal/platform/security/password"

	"github.com/jackc/pgx/v5/pgxpool"
)

func NewLoginService(
	pool *pgxpool.Pool,
	environment string,
) (*auth.LoginService, *observability.AuthMetrics, error) {
	if pool == nil {
		return nil, nil, fmt.Errorf("database pool is required")
	}

	usernameValidator, err := sanitizer.NewUsernameValidator()
	if err != nil {
		return nil, nil, fmt.Errorf(
			"initialize username validator: %w",
			err,
		)
	}

	repository := postgres.NewAuthRepository(pool)
	passwordManager := password.NewArgon2id()
	authLogger := logger.New(environment)

	authMetrics := observability.NewAuthMetrics()
	loginMetrics := observability.NewLoginMetricsAdapter(authMetrics)

	loginService, err := auth.NewLoginService(
		repository,
		passwordManager,
		usernameValidator,
		authLogger,
		loginMetrics,
	)
	if err != nil {
		return nil, nil, fmt.Errorf(
			"initialize login service: %w",
			err,
		)
	}

	return loginService, authMetrics, nil
}
