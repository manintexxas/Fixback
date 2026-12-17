package bootstrap

import (
	"errors"
	"fmt"
	"log/slog"

	appChat "FB/internal/application/chat"
	"FB/internal/infrastructure/persistence/postgres"
	"FB/internal/platform/config"
	"FB/internal/platform/security/token"
	chatHandler "FB/internal/transport/http/handler"

	"github.com/jackc/pgx/v5/pgxpool"
)

// NewChatHandler builds Chat without registering routes on the shared API
// engine. The entry point will wire it during the final integration stage.
func NewChatHandler(pool *pgxpool.Pool, authConfig config.AuthConfig, logger *slog.Logger) (*chatHandler.ChatHandler, error) {
	if pool == nil {
		return nil, errors.New("database pool is required")
	}
	accessTokens, err := token.NewJWTManager(authConfig.JWTSigningKey, "fixback", "fixback-user-api")
	if err != nil {
		return nil, fmt.Errorf("initialize Chat access token verifier: %w", err)
	}
	repository := postgres.NewChatRepository(pool)
	service, err := appChat.NewService(repository)
	if err != nil {
		return nil, fmt.Errorf("initialize Chat service: %w", err)
	}
	handler, err := chatHandler.NewChatHandler(service, accessTokens, logger)
	if err != nil {
		return nil, fmt.Errorf("initialize Chat HTTP handler: %w", err)
	}
	return handler, nil
}
