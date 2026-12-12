package internaltest

import (
	"context"
	"io"
	"log/slog"
	"sync"
	"testing"
	"time"

	appauth "FB/internal/application/auth"
	"FB/internal/domain/identity"
	"FB/internal/platform/observability"
	"FB/internal/platform/security/token"
	authhandler "FB/internal/transport/http/handler"

	"github.com/gin-gonic/gin"
)

type batch4FakeClock struct {
	mu  sync.Mutex
	now time.Time
}

func newBatch4FakeClock(start time.Time) *batch4FakeClock {
	return &batch4FakeClock{now: start}
}

func (c *batch4FakeClock) Now() time.Time {
	c.mu.Lock()
	defer c.mu.Unlock()

	return c.now
}

func (c *batch4FakeClock) Advance(duration time.Duration) {
	c.mu.Lock()
	defer c.mu.Unlock()

	c.now = c.now.Add(duration)
}

type batch4FakeLogin struct {
	mu sync.Mutex

	user  identity.User
	err   error
	calls int
}

func newBatch4FakeLogin(
	user identity.User,
	err error,
) *batch4FakeLogin {
	return &batch4FakeLogin{
		user: user,
		err:  err,
	}
}

func (m *batch4FakeLogin) Authenticate(
	ctx context.Context,
	username string,
	plainPassword string,
) (identity.User, error) {
	m.mu.Lock()
	m.calls++
	user := m.user
	err := m.err
	m.mu.Unlock()

	if ctxErr := ctx.Err(); ctxErr != nil {
		return identity.User{}, ctxErr
	}

	if err != nil {
		return identity.User{}, err
	}

	return user, nil
}

func (m *batch4FakeLogin) Calls() int {
	m.mu.Lock()
	defer m.mu.Unlock()

	return m.calls
}

type batch4FakeSessionManager struct {
	mu sync.Mutex

	startCalls int
	startErr   error
}

func (m *batch4FakeSessionManager) Start(
	ctx context.Context,
	userID string,
) (appauth.TokenPair, error) {
	m.mu.Lock()
	m.startCalls++
	err := m.startErr
	m.mu.Unlock()

	if err != nil {
		return appauth.TokenPair{}, err
	}
	if ctxErr := ctx.Err(); ctxErr != nil {
		return appauth.TokenPair{}, ctxErr
	}

	return appauth.TokenPair{
		AccessToken:  "batch4-access-token",
		RefreshToken: "batch4-refresh-token",
		TokenType:    "Bearer",
		ExpiresIn:    900,
	}, nil
}

func (m *batch4FakeSessionManager) Refresh(
	ctx context.Context,
	refreshToken string,
) (appauth.TokenPair, error) {
	if err := ctx.Err(); err != nil {
		return appauth.TokenPair{}, err
	}

	return appauth.TokenPair{}, appauth.ErrInvalidRefreshToken
}

func (m *batch4FakeSessionManager) Logout(
	ctx context.Context,
	refreshToken string,
) error {
	return ctx.Err()
}

func (m *batch4FakeSessionManager) LogoutAll(
	ctx context.Context,
	userID string,
) error {
	return ctx.Err()
}

func (m *batch4FakeSessionManager) StartCalls() int {
	m.mu.Lock()
	defer m.mu.Unlock()

	return m.startCalls
}

type batch4FakeAccessTokenVerifier struct{}

func (batch4FakeAccessTokenVerifier) Verify(
	raw string,
) (token.Claims, error) {
	return token.Claims{}, token.ErrInvalidAccessToken
}

func newBatch4RateLimiter(
	t testing.TB,
	config appauth.LoginRateLimitConfig,
	clock *batch4FakeClock,
	logger *slog.Logger,
	metrics *observability.AuthMetrics,
) *appauth.InMemoryLoginRateLimiter {
	t.Helper()

	limiter, err := appauth.NewInMemoryLoginRateLimiterWithClock(
		config,
		logger,
		metrics,
		clock.Now,
	)
	if err != nil {
		t.Fatalf("NewInMemoryLoginRateLimiterWithClock() error = %v", err)
	}

	return limiter
}

func newBatch4TestLogger() *slog.Logger {
	return slog.New(
		slog.NewTextHandler(io.Discard, &slog.HandlerOptions{
			Level: slog.LevelDebug,
		}),
	)
}

func newBatch4HTTPRouter(
	t testing.TB,
	login *batch4FakeLogin,
	sessions *batch4FakeSessionManager,
	limiter appauth.LoginRateLimiter,
	metrics *observability.AuthMetrics,
) *gin.Engine {
	t.Helper()

	gin.SetMode(gin.TestMode)

	logger := newBatch4TestLogger()

	handler, err := authhandler.NewAuthHandler(
		login,
		sessions,
		batch4FakeAccessTokenVerifier{},
		limiter,
		metrics,
		logger,
	)
	if err != nil {
		t.Fatalf("NewAuthHandler() error = %v", err)
	}

	engine := gin.New()
	engine.Use(gin.Recovery())
	handler.RegisterRoutes(engine)

	return engine
}
