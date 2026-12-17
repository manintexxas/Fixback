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

	"FB/internal/bootstrap"
	httpdelivery "FB/internal/location/delivery/http"
	"FB/internal/location/mockgps"
	"FB/internal/platform/config"
	"FB/internal/platform/database"
	platformlogger "FB/internal/platform/logger"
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

	postsConfig, err := config.LoadPostsConfig(cfg.App.Environment)
	if err != nil {
		return fmt.Errorf("load Posts mode config: %w", err)
	}

	if err := cfg.Auth.ValidateRecovery(); err != nil {
		return fmt.Errorf("validate authentication and recovery secrets: %w", err)
	}

	recoverySettings, err := config.LoadRecoveryRuntimeConfig(cfg.App.Environment)
	if err != nil {
		return fmt.Errorf("load recovery runtime configuration: %w", err)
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

	authModule, err := bootstrap.NewAuthModule(
		pool,
		cfg.Auth,
		rateLimitSettings,
		recoverySettings,
		authTimeoutSettings.RequestTimeout,
		appLogger,
	)
	if err != nil {
		return fmt.Errorf(
			"initialize authentication module: %w",
			err,
		)
	}

	apiHandler := apirouter.New(
		cfg.App.Environment,
		locationMux,
		pool,
	)

	authModule.Handler.RegisterRoutes(apiHandler)
	authModule.RecoveryHandler.RegisterRoutes(apiHandler)
	authModule.RegistrationHandler.RegisterRoutes(apiHandler)
	authModule.ProfileHandler.RegisterRoutes(apiHandler)
	authModule.AccountSettingsHandler.RegisterRoutes(apiHandler)

	experienceHandler, err := bootstrap.NewExperienceHandler(
		pool,
		cfg.Auth,
		cfg.App.Environment,
		appLogger,
	)
	if err != nil {
		return fmt.Errorf("initialize EXP module: %w", err)
	}
	experienceHandler.RegisterRoutes(apiHandler)

	notificationsHandler, err := bootstrap.NewNotificationHandler(
		pool,
		cfg.Auth.JWTSigningKey,
		appLogger,
	)
	if err != nil {
		return fmt.Errorf("initialize notification module: %w", err)
	}
	notificationsHandler.RegisterRoutes(apiHandler)

	chatHandler, err := bootstrap.NewChatHandler(pool, cfg.Auth, appLogger)
	if err != nil {
		return fmt.Errorf("initialize Chat module: %w", err)
	}
	chatHandler.RegisterRoutes(apiHandler)

	postService, err := bootstrap.NewPostService(pool, cfg.Storage, postsConfig)
	if err != nil {
		return fmt.Errorf("initialize post workflow: %w", err)
	}

	postsHandler, err := bootstrap.NewPostsHandler(
		postService,
		cfg.Auth,
		appLogger,
		postsConfig,
	)
	if err != nil {
		return fmt.Errorf("initialize Posts module: %w", err)
	}
	postsHandler.RegisterRoutes(apiHandler)

	// Social interactions are deliberately process-local and development-only.
	// They are exposed only beside the explicit isolated Posts mock mode, so
	// testing never writes Like/Comment/Share/Connect state to PostgreSQL.
	if cfg.App.Environment == "development" && postsConfig.Mode == config.PostsModeMock {
		socialHandler, err := bootstrap.NewMockSocialHandler(
			postService,
			pool,
			cfg.Auth,
			appLogger,
		)
		if err != nil {
			return fmt.Errorf("initialize mock social actions: %w", err)
		}
		socialHandler.RegisterRoutes(apiHandler)
	}


	mediaInspectionHandler, err := bootstrap.NewMediaInspectionHandler(
		cfg.Auth,
		appLogger,
	)
	if err != nil {
		return fmt.Errorf("initialize media inspection module: %w", err)
	}
	mediaInspectionHandler.RegisterRoutes(apiHandler)

	postAnalysisHandler, err := bootstrap.NewPostAnalysisHandler(
		cfg.Auth,
		appLogger,
		postService,
		postsConfig,
	)
	if err != nil {
		return fmt.Errorf("initialize post analysis module: %w", err)
	}

	postNotificationService, err := bootstrap.NewNotificationService(pool)
	if err != nil {
		return fmt.Errorf("initialize post notification publisher: %w", err)
	}
	postAnalysisHandler.SetNotificationPublisher(postNotificationService)
	postAnalysisHandler.RegisterRoutes(apiHandler)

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
