package bootstrap

import (
	"errors"
	"fmt"
	"log/slog"

	appsocial "FB/internal/application/social"
	appPost "FB/internal/application/post"
	"FB/internal/infrastructure/mockpost"
	"FB/internal/infrastructure/persistence/postgres"
	"FB/internal/platform/config"
	"FB/internal/platform/security/token"
	socialHandler "FB/internal/transport/http/handler"

	"github.com/jackc/pgx/v5/pgxpool"
)

// NewMockSocialHandler combines volatile social actions with read-only public
// account lookup. Interaction state is process-local; the database is queried
// only for public identity and cumulative profile display counters.
func NewMockSocialHandler(posts *appPost.Service, pool *pgxpool.Pool, authConfig config.AuthConfig, logger *slog.Logger) (*socialHandler.SocialHandler, error) {
	if posts == nil { return nil, errors.New("post service is required for mock social actions") }
	if pool == nil { return nil, errors.New("database pool is required for public profile lookup") }

	repository := mockpost.NewMemorySocialRepository()
	profiles := postgres.NewSocialProfileRepository(pool)
	service, err := appsocial.NewService(repository, posts, profiles)
	if err != nil { return nil, fmt.Errorf("initialize in-memory social service: %w", err) }

	accessTokens, err := token.NewJWTManager(authConfig.JWTSigningKey, "fixback", "fixback-user-api")
	if err != nil { return nil, fmt.Errorf("initialize social access token verifier: %w", err) }

	handler, err := socialHandler.NewSocialHandler(service, accessTokens, logger)
	if err != nil { return nil, fmt.Errorf("initialize social HTTP handler: %w", err) }
	return handler, nil
}
