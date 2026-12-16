package bootstrap

import (
	"errors"
	"fmt"
	"log/slog"

	appExperience "FB/internal/application/experience"
	"FB/internal/infrastructure/persistence/postgres"
	"FB/internal/platform/config"
	"FB/internal/platform/security/token"
	experienceHandler "FB/internal/transport/http/handler"

	"github.com/jackc/pgx/v5/pgxpool"
)

func NewExperienceHandler(
	pool *pgxpool.Pool,
	authConfig config.AuthConfig,
	environment string,
	logger *slog.Logger,
) (*experienceHandler.ExperienceHandler, error) {
	if pool == nil {
		return nil, errors.New("database pool is required")
	}
	accessTokens, err := token.NewJWTManager(
		authConfig.JWTSigningKey,
		"fixback",
		"fixback-user-api",
	)
	if err != nil {
		return nil, fmt.Errorf("initialize EXP access token verifier: %w", err)
	}
	repository := postgres.NewExperienceRepository(pool)
	service, err := appExperience.NewService(repository)
	if err != nil {
		return nil, fmt.Errorf("initialize EXP service: %w", err)
	}
	handler, err := experienceHandler.NewExperienceHandler(
		service,
		accessTokens,
		environment,
		logger,
	)
	if err != nil {
		return nil, fmt.Errorf("initialize EXP HTTP handler: %w", err)
	}
	return handler, nil
}
