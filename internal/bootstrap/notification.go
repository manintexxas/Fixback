package bootstrap

import (
	"errors"
	"fmt"
	"log/slog"

	appNotification "FB/internal/application/notification"
	"FB/internal/infrastructure/persistence/postgres"
	"FB/internal/platform/security/token"
	notificationHandler "FB/internal/transport/http/handler"

	"github.com/jackc/pgx/v5/pgxpool"
)

func NewNotificationService(pool *pgxpool.Pool) (*appNotification.Service, error) {
	if pool == nil {
		return nil, errors.New("database pool is required")
	}
	repository := postgres.NewNotificationRepository(pool)
	service, err := appNotification.NewService(repository)
	if err != nil {
		return nil, fmt.Errorf("initialize notification service: %w", err)
	}
	return service, nil
}

func NewNotificationHandler(
	pool *pgxpool.Pool,
	jwtSigningKey string,
	logger *slog.Logger,
) (*notificationHandler.NotificationHandler, error) {
	if pool == nil {
		return nil, errors.New("database pool is required")
	}
	verifier, err := token.NewJWTManager(jwtSigningKey, "fixback", "fixback-user-api")
	if err != nil {
		return nil, fmt.Errorf("initialize notification access token verifier: %w", err)
	}
	service, err := NewNotificationService(pool)
	if err != nil {
		return nil, err
	}
	handler, err := notificationHandler.NewNotificationHandler(service, verifier, logger)
	if err != nil {
		return nil, fmt.Errorf("initialize notification HTTP handler: %w", err)
	}
	return handler, nil
}
