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

	httpdelivery "FB/internal/location/delivery/http"
	"FB/internal/location/mockgps"
	"FB/internal/platform/config"

	"github.com/jackc/pgx/v5/pgxpool"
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

	dbConfig, err := pgxpool.ParseConfig(cfg.Database.URL)
	if err != nil {
		return fmt.Errorf("parse database config: %w", err)
	}

	dbConfig.MaxConns = int32(cfg.Database.MaxOpenConns)
	dbConfig.MaxConnLifetime = cfg.Database.ConnMaxLifetime

	dbCtx, cancelDB := context.WithTimeout(
		context.Background(),
		10*time.Second,
	)
	defer cancelDB()

	pool, err := pgxpool.NewWithConfig(dbCtx, dbConfig)
	if err != nil {
		return fmt.Errorf("initialize database pool: %w", err)
	}
	defer pool.Close()

	if err := pool.Ping(dbCtx); err != nil {
		return fmt.Errorf("connect to database: %w", err)
	}

	var database, user string
	if err := pool.QueryRow(
		dbCtx,
		"SELECT current_database(), current_user",
	).Scan(&database, &user); err != nil {
		return fmt.Errorf("verify database connection: %w", err)
	}

	log.Printf("database connected: database=%s user=%s", database, user)

	mux := http.NewServeMux()

	mockConfig, mockEnabled, err := mockgps.LoadConfigFromEnv()
	if err != nil {
		return fmt.Errorf("load mock location config: %w", err)
	}

	var simulator *mockgps.Simulator

	if mockEnabled {
		if cfg.App.Environment != "development" {
			return fmt.Errorf("mock location cannot run outside development")
		}

		simulator, err = mockgps.New(mockConfig)
		if err != nil {
			return fmt.Errorf("initialize mock location simulator: %w", err)
		}

		if err := httpdelivery.RegisterMockGPSRoutes(
			mux,
			cfg.App.Environment,
			simulator,
		); err != nil {
			return fmt.Errorf("register mock location routes: %w", err)
		}

		defer simulator.Stop()
	}

	if err := registerLocationAPI(
		mux,
		pool,
		cfg.App.Environment,
	); err != nil {
		return fmt.Errorf("register location API: %w", err)
	}

	mux.HandleFunc("/healthz", func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "application/json")
		_, _ = fmt.Fprintln(w, `{"status":"ok"}`)
	})

	mux.HandleFunc("/readyz", func(w http.ResponseWriter, r *http.Request) {
		ctx, cancel := context.WithTimeout(r.Context(), 2*time.Second)
		defer cancel()

		w.Header().Set("Content-Type", "application/json")

		if err := pool.Ping(ctx); err != nil {
			w.WriteHeader(http.StatusServiceUnavailable)
			_, _ = fmt.Fprintln(w, `{"status":"unavailable"}`)
			return
		}

		_, _ = fmt.Fprintln(w, `{"status":"ready"}`)
	})

	var serverHandler http.Handler = mux

	if cfg.App.Environment == "development" {
		serverHandler = withDevelopmentCORS(mux)
	}

	server := &http.Server{
		Addr:         net.JoinHostPort(cfg.HTTP.Host, strconv.Itoa(cfg.HTTP.Port)),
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
			return fmt.Errorf("shutdown HTTP server: %w", err)
		}

		log.Println("API server stopped")
	}

	return nil
}
