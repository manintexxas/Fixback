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
	// Load application configuration.
	cfg, err := config.Load()
	if err != nil {
		return fmt.Errorf("load config: %w", err)
	}

	// Validate authentication secrets before starting the application.
	if err := cfg.Auth.Validate(); err != nil {
		return fmt.Errorf("validate authentication secrets: %w", err)
	}

	// Initialize database connection.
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

	// Preserve existing Location delivery handlers.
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

	// Initialize logger.
	appLogger := platformlogger.New(cfg.App.Environment)

	// Initialize username validator.
	usernameValidator, err := sanitizer.NewUsernameValidator()
	if err != nil {
		return fmt.Errorf(
			"initialize username validator: %w",
			err,
		)
	}

	// Initialize login metrics.
	loginMetrics := observability.NewAuthMetrics()

	// Initialize existing Batch 2 login service.
	loginService, err := appauth.NewLoginService(
		postgres.NewAuthRepository(pool),
		password.NewArgon2id(),
		usernameValidator,
		appLogger,
		loginMetrics,
	)
	if err != nil {
		return fmt.Errorf("initialize login service: %w", err)
	}

	// Initialize access JWT manager.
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

	// Initialize refresh token manager.
	refreshTokens, err := token.NewRefreshTokenManager(
		cfg.Auth.RefreshTokenPepper,
	)
	if err != nil {
		return fmt.Errorf(
			"initialize refresh token manager: %w",
			err,
		)
	}

	// Initialize persistent session service.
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

	// Initialize the existing API router.
	// Location routes remain available through the legacy handler.
	apiHandler := apirouter.New(
		cfg.App.Environment,
		locationMux,
		pool,
	)

	// Register authentication routes on the same Gin engine.
	authAPI, err := authhandler.NewAuthHandler(
		loginService,
		sessionService,
		accessTokens,
		appLogger,
	)
	if err != nil {
		return fmt.Errorf(
			"initialize authentication handler: %w",
			err,
		)
	}

	authAPI.RegisterRoutes(apiHandler)

	// Preserve Development CORS.
	var serverHandler http.Handler = apiHandler

	if cfg.App.Environment == "development" {
		serverHandler = withDevelopmentCORS(apiHandler)
	}

	// Initialize HTTP server.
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

	// Handle graceful shutdown.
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
			return fmt.Errorf("shutdown HTTP server: %w", err)
		}

		log.Println("API server stopped")
	}

	return nil
}
