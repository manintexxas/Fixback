package bootstrap

import (
	"errors"
	"fmt"
	"log/slog"

	appPost "FB/internal/application/post"
	"FB/internal/infrastructure/persistence/postgres"
	"FB/internal/infrastructure/storage/localmedia"
	"FB/internal/platform/config"
	"FB/internal/platform/security/token"
	postHandler "FB/internal/transport/http/handler"

	"github.com/jackc/pgx/v5/pgxpool"
)

func NewPostService(pool *pgxpool.Pool, storageConfig config.StorageConfig) (*appPost.Service, error) {
	if pool == nil {
		return nil, errors.New("database pool is required")
	}
	mediaStore, err := localmedia.New(storageConfig.LocalRoot)
	if err != nil {
		return nil, fmt.Errorf("initialize post media storage: %w", err)
	}
	repository := postgres.NewPostRepository(pool)
	service, err := appPost.NewService(repository, mediaStore)
	if err != nil {
		return nil, fmt.Errorf("initialize Posts service: %w", err)
	}
	return service, nil
}

func NewPostsHandler(service *appPost.Service, authConfig config.AuthConfig, logger *slog.Logger) (*postHandler.PostsHandler, error) {
	if service == nil {
		return nil, errors.New("post service is required")
	}
	accessTokens, err := token.NewJWTManager(authConfig.JWTSigningKey, "fixback", "fixback-user-api")
	if err != nil {
		return nil, fmt.Errorf("initialize Posts access token verifier: %w", err)
	}
	handler, err := postHandler.NewPostsHandler(service, accessTokens, logger)
	if err != nil {
		return nil, fmt.Errorf("initialize Posts HTTP handler: %w", err)
	}
	return handler, nil
}
