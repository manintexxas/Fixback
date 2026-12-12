package main

import (
	"context"
	"errors"
	"fmt"
	"log"
	"net"
	"net/http"
	"os"
	"os/signal"
	"strconv"
	"syscall"
	"time"

	appauth "FB/internal/application/auth"
	"FB/internal/infrastructure/persistence/postgres"
	httpdelivery "FB/internal/location/delivery/http"
	"FB/internal/location/mockgps"
	"FB/internal/platform/config"
	"FB/internal/platform/database"
	platformlogger "FB/internal/platform/logger"
	"FB/internal/platform/observability"
	"FB/internal/platform/sanitizer"
	"FB/internal/platform/security/password"
	"FB/internal/platform/security/token"
	authhandler "FB/internal/transport/http/handler"
	apirouter "FB/internal/transport/http/router"
)

func main() {
	if err := run(); err != nil {
		log.Fatal(err)
	}
}

func run() error {
	cfg, err := config.Load()
	if err != nil {
		return fmt.Errorf("load config: %w", err)
	}

	if err := cfg.Auth.Validate(); err != nil {
		return fmt.Errorf("validate authentication secrets: %w", err)
	}

	rateLimitSettings, err := config.LoadLoginRateLimitConfig()
	if err != nil {
		return fmt.Errorf("load login rate limit config: %w", err)
	}

	authTimeoutSettings, err := config.LoadAuthTimeoutConfig()
	if err != nil {
		return fmt.Errorf("load authentication timeout config: %w", err)
	}

	if err := authTimeoutSettings.ValidateHTTPWriteTimeout(
		cfg.HTTP.WriteTimeout,
	); err != nil {
		return fmt.Errorf(
			"validate authentication write timeout configuration: %w",
			err,
		)
	}

	if err := authTimeoutSettings.ValidateShutdownTimeout(
		cfg.HTTP.ShutdownTimeout,
	); err != nil {
		return fmt.Errorf(
			"validate authentication shutdown timeout configuration: %w",
			err,
		)
	}

	dbCtx, cancelDB := context.WithTimeout(
		context.Background(),
		10*time.Second,
	)
	defer cancelDB()

	pool, err := database.Open(dbCtx, cfg.Database)
	if err != nil {
		return fmt.Errorf("open database: %w", err)
	}
	defer pool.Close()

	var currentDatabase, currentUser string

	if err := pool.QueryRow(
		dbCtx,
		"SELECT current_database(), current_user",
	).Scan(&currentDatabase, &currentUser); err != nil {
		return fmt.Errorf("verify database connection: %w", err)
	}

	log.Printf(
		"database connected: database=%s user=%s",
		currentDatabase,
		currentUser,
	)

	locationMux := http.NewServeMux()

	mockConfig, mockEnabled, err := mockgps.LoadConfigFromEnv()
	if err != nil {
		return fmt.Errorf("load mock location config: %w", err)
	}

	var simulator *mockgps.Simulator

	if mockEnabled {
		if cfg.App.Environment != "development" {
			return fmt.Errorf(
				"mock location cannot run outside development",
			)
		}

		simulator, err = mockgps.New(mockConfig)
		if err != nil {
			return fmt.Errorf(
				"initialize mock location simulator: %w",
				err,
			)
		}

		if err := httpdelivery.RegisterMockGPSRoutes(
			locationMux,
			cfg.App.Environment,
			simulator,
		); err != nil {
			return fmt.Errorf(
				"register mock location routes: %w",
				err,
			)
		}

		defer simulator.Stop()
	}

	if err := registerLocationAPI(
		locationMux,
		pool,
		cfg.App.Environment,
	); err != nil {
		return fmt.Errorf("register location API: %w", err)
	}

	appLogger := platformlogger.New(cfg.App.Environment)

	loginMetrics := observability.NewAuthMetrics()
	loginServiceMetrics := observability.NewLoginMetricsAdapter(loginMetrics)
	authRequestMetrics := observability.NewAuthRequestMetrics(loginMetrics)

	usernameValidator, err := sanitizer.NewUsernameValidator()
	if err != nil {
		return fmt.Errorf(
			"initialize username validator: %w",
			err,
		)
	}

	loginService, err := appauth.NewLoginService(
		postgres.NewAuthRepository(pool),
		password.NewArgon2id(),
		usernameValidator,
		appLogger,
		loginServiceMetrics,
	)
	if err != nil {
		return fmt.Errorf("initialize login service: %w", err)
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
		appLogger,
		loginMetrics,
	)
	if err != nil {
		return fmt.Errorf("initialize login rate limiter: %w", err)
	}

	accessTokens, err := token.NewJWTManager(
		cfg.Auth.JWTSigningKey,
		"fixback",
		"fixback-user-api",
	)
	if err != nil {
		return fmt.Errorf(
			"initialize access token manager: %w",
			err,
		)
	}

	refreshTokens, err := token.NewRefreshTokenManager(
		cfg.Auth.RefreshTokenPepper,
	)
	if err != nil {
		return fmt.Errorf(
			"initialize refresh token manager: %w",
			err,
		)
	}

	sessionService, err := appauth.NewSessionService(
		postgres.NewSessionRepository(pool),
		accessTokens,
		refreshTokens,
		appLogger,
	)
	if err != nil {
		return fmt.Errorf(
			"initialize session service: %w",
			err,
		)
	}

	apiHandler := apirouter.New(
		cfg.App.Environment,
		locationMux,
		pool,
	)

	authAPI, err := authhandler.NewAuthHandler(
		loginService,
		sessionService,
		accessTokens,
		loginRateLimiter,
		authRequestMetrics,
		appLogger,
		authTimeoutSettings.RequestTimeout,
	)
	if err != nil {
		return fmt.Errorf(
			"initialize authentication handler: %w",
			err,
		)
	}

	authAPI.RegisterRoutes(apiHandler)

	var serverHandler http.Handler = apiHandler

	if cfg.App.Environment == "development" {
		serverHandler = withDevelopmentCORS(apiHandler)
	}

	server := &http.Server{
		Addr: net.JoinHostPort(
			cfg.HTTP.Host,
			strconv.Itoa(cfg.HTTP.Port),
		),
		Handler:      serverHandler,
		ReadTimeout:  cfg.HTTP.ReadTimeout,
		WriteTimeout: cfg.HTTP.WriteTimeout,
		IdleTimeout:  cfg.HTTP.IdleTimeout,
	}

	serverCtx, stop := signal.NotifyContext(
		context.Background(),
		os.Interrupt,
		syscall.SIGTERM,
	)
	defer stop()

	serverErr := make(chan error, 1)

	go func() {
		log.Printf("API listening on http://%s", server.Addr)
		serverErr <- server.ListenAndServe()
	}()

	select {
	case err := <-serverErr:
		if !errors.Is(err, http.ErrServerClosed) {
			return fmt.Errorf("HTTP server: %w", err)
		}

	case <-serverCtx.Done():
		shutdownCtx, cancel := context.WithTimeout(
			context.Background(),
			cfg.HTTP.ShutdownTimeout,
		)
		defer cancel()

		if err := server.Shutdown(shutdownCtx); err != nil {
			// Shutdown stops accepting new connections but may leave active
			// handlers running after its deadline. Force-close those connections
			// so their request contexts are canceled before dependencies close.
			if closeErr := server.Close(); closeErr != nil {
				return errors.Join(
					fmt.Errorf("graceful HTTP shutdown: %w", err),
					fmt.Errorf("force-close HTTP server: %w", closeErr),
				)
			}

			return fmt.Errorf(
				"graceful HTTP shutdown timed out; active connections were force-closed: %w",
				err,
			)
		}

		log.Println("API server stopped")
	}

	return nil
}
