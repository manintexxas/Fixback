package bootstrap

import (
	"context"
	"errors"
	"fmt"
	"log/slog"

	appPost "FB/internal/application/post"
	"FB/internal/infrastructure/mockpost"
	"FB/internal/infrastructure/persistence/postgres"
	"FB/internal/infrastructure/storage/localmedia"
	"FB/internal/platform/config"
	"FB/internal/platform/security/token"
	postHandler "FB/internal/transport/http/handler"

	"github.com/jackc/pgx/v5/pgxpool"
)

func NewPostService(pool *pgxpool.Pool, storageConfig config.StorageConfig, postsConfig ...config.PostsConfig) (*appPost.Service, error) {
	if len(postsConfig) > 1 {
		return nil, errors.New("only one Posts configuration may be provided")
	}
	mode := config.PostsModeLive
	if len(postsConfig) == 1 && postsConfig[0].Mode != "" {
		mode = postsConfig[0].Mode
	}

	switch mode {
	case config.PostsModeMock:
		repository := mockpost.NewMemoryRepository()
		if pool != nil {
			profiles := postgres.NewProfileRepository(pool)
			repository.SetAuthorUsernameResolver(func(ctx context.Context, userID string) (string, error) {
				profile, err := profiles.FindActiveProfileByID(ctx, userID)
				if err != nil {
					return "", err
				}
				return profile.Username, nil
			})
		}
		mediaStore := mockpost.NewMemoryMediaStore()
		service, err := appPost.NewService(repository, mediaStore)
		if err != nil {
			return nil, fmt.Errorf("initialize in-memory Posts service: %w", err)
		}
		return service, nil
	case config.PostsModeLive:
		if pool == nil {
			return nil, errors.New("database pool is required for live Posts mode")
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
	default:
		return nil, fmt.Errorf("unsupported Posts mode %q", mode)
	}
}

func NewPostsHandler(service *appPost.Service, authConfig config.AuthConfig, logger *slog.Logger, postsConfig ...config.PostsConfig) (*postHandler.PostsHandler, error) {
	if service == nil {
		return nil, errors.New("post service is required")
	}
	if len(postsConfig) > 1 {
		return nil, errors.New("only one Posts configuration may be provided")
	}
	mode := string(config.PostsModeLive)
	if len(postsConfig) == 1 && postsConfig[0].Mode != "" {
		mode = string(postsConfig[0].Mode)
	}
	accessTokens, err := token.NewJWTManager(authConfig.JWTSigningKey, "fixback", "fixback-user-api")
	if err != nil {
		return nil, fmt.Errorf("initialize Posts access token verifier: %w", err)
	}
	handler, err := postHandler.NewPostsHandler(service, accessTokens, logger, mode)
	if err != nil {
		return nil, fmt.Errorf("initialize Posts HTTP handler: %w", err)
	}
	return handler, nil
}
