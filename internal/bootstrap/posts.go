package bootstrap

import (
	"errors"
	"fmt"
	"log/slog"

	appPost "FB/internal/application/post"
	"FB/internal/infrastructure/persistence/postgres"
	"FB/internal/platform/config"
	"FB/internal/platform/security/token"
	postHandler "FB/internal/transport/http/handler"

	"github.com/jackc/pgx/v5/pgxpool"
)

func NewPostsHandler(
	pool *pgxpool.Pool,
	authConfig config.AuthConfig,
	logger *slog.Logger,
) (*postHandler.PostsHandler, error) {
	if pool == nil {
		return nil, errors.New("database pool is required")
	}

	accessTokens, err := token.NewJWTManager(
		authConfig.JWTSigningKey,
		"fixback",
		"fixback-user-api",
	)
	if err != nil {
		return nil, fmt.Errorf("initialize Posts access token verifier: %w", err)
	}

	repository := postgres.NewPostRepository(pool)
	service, err := appPost.NewService(repository)
	if err != nil {
		return nil, fmt.Errorf("initialize Posts service: %w", err)
	}

	handler, err := postHandler.NewPostsHandler(service, accessTokens, logger)
	if err != nil {
		return nil, fmt.Errorf("initialize Posts HTTP handler: %w", err)
	}

	return handler, nil
}
