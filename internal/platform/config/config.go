package config

import (
	"errors"
	"fmt"
	"net/url"
	"os"
	"strconv"
	"strings"
	"time"

	"github.com/joho/godotenv"
)

type Config struct {
	App      AppConfig
	HTTP     HTTPConfig
	Database DatabaseConfig
	Storage  StorageConfig
	Upload   UploadConfig
	Image    ImageConfig
	Auth     AuthConfig
}

type AppConfig struct {
	Name        string
	Environment string
}

type HTTPConfig struct {
	Host            string
	Port            int
	ReadTimeout     time.Duration
	WriteTimeout    time.Duration
	IdleTimeout     time.Duration
	ShutdownTimeout time.Duration
}

type DatabaseConfig struct {
	URL             string
	MaxOpenConns    int
	MaxIdleConns    int
	ConnMaxLifetime time.Duration
}

type StorageConfig struct {
	LocalRoot string
}

type UploadConfig struct {
	MaxBytes int64
}

type ImageConfig struct {
	MaxWidth          int
	MaxHeight         int
	MaxPixels         int64
	DecodeConcurrency int
	ProcessingTimeout time.Duration
	NormalizedMaxEdge int
}

func Load() (Config, error) {
	if err := godotenv.Load(); err != nil && !errors.Is(err, os.ErrNotExist) {
		return Config{}, fmt.Errorf("load .env: %w", err)
	}

	cfg := Config{

		App: AppConfig{
			Name:        getEnv("APP_NAME", "fixback"),
			Environment: getEnv("APP_ENV", "development"),
		},

		HTTP: HTTPConfig{
			Host:            getEnv("HTTP_HOST", "127.0.0.1"),
			Port:            8080,
			ReadTimeout:     10 * time.Second,
			WriteTimeout:    15 * time.Second,
			IdleTimeout:     60 * time.Second,
			ShutdownTimeout: 10 * time.Second,
		},

		Database: DatabaseConfig{
			URL:             getEnv("DATABASE_URL", ""),
			MaxOpenConns:    10,
			MaxIdleConns:    5,
			ConnMaxLifetime: 30 * time.Minute,
		},

		Storage: StorageConfig{
			LocalRoot: getEnv("STORAGE_LOCAL_ROOT", "./storage"),
		},

		Upload: UploadConfig{
			MaxBytes: 8 * 1024 * 1024, // 8 MiB
		},

		Image: ImageConfig{
			MaxWidth:          8000,
			MaxHeight:         8000,
			MaxPixels:         24_000_000,
			DecodeConcurrency: 2,
			ProcessingTimeout: 15 * time.Second,
			NormalizedMaxEdge: 1600,
		},
	}

	authConfig, err := loadAuthConfig()
	if err != nil {
		return Config{}, err
	}
	cfg.Auth = authConfig

	if cfg.HTTP.Port, err = getEnvInt("HTTP_PORT", cfg.HTTP.Port); err != nil {
		return Config{}, err
	}

	if cfg.HTTP.ReadTimeout, err = getEnvDuration("HTTP_READ_TIMEOUT", cfg.HTTP.ReadTimeout); err != nil {
		return Config{}, err
	}

	if cfg.HTTP.WriteTimeout, err = getEnvDuration("HTTP_WRITE_TIMEOUT", cfg.HTTP.WriteTimeout); err != nil {
		return Config{}, err
	}

	if cfg.HTTP.IdleTimeout, err = getEnvDuration("HTTP_IDLE_TIMEOUT", cfg.HTTP.IdleTimeout); err != nil {
		return Config{}, err
	}

	if cfg.HTTP.ShutdownTimeout, err = getEnvDuration("HTTP_SHUTDOWN_TIMEOUT", cfg.HTTP.ShutdownTimeout); err != nil {
		return Config{}, err
	}

	if cfg.Database.MaxOpenConns, err = getEnvInt("DB_MAX_OPEN_CONNS", cfg.Database.MaxOpenConns); err != nil {
		return Config{}, err
	}

	if cfg.Database.MaxIdleConns, err = getEnvInt("DB_MAX_IDLE_CONNS", cfg.Database.MaxIdleConns); err != nil {
		return Config{}, err
	}

	if cfg.Database.ConnMaxLifetime, err = getEnvDuration("DB_CONN_MAX_LIFETIME", cfg.Database.ConnMaxLifetime); err != nil {
		return Config{}, err
	}

	// Upload configuration
	if cfg.Upload.MaxBytes, err = getEnvInt64("UPLOAD_MAX_BYTES", cfg.Upload.MaxBytes); err != nil {
		return Config{}, err
	}

	// Image configuration
	if cfg.Image.MaxWidth, err = getEnvInt("IMAGE_MAX_WIDTH", cfg.Image.MaxWidth); err != nil {
		return Config{}, err
	}

	if cfg.Image.MaxHeight, err = getEnvInt("IMAGE_MAX_HEIGHT", cfg.Image.MaxHeight); err != nil {
		return Config{}, err
	}

	if cfg.Image.MaxPixels, err = getEnvInt64("IMAGE_MAX_PIXELS", cfg.Image.MaxPixels); err != nil {
		return Config{}, err
	}

	if cfg.Image.DecodeConcurrency, err = getEnvInt("IMAGE_DECODE_CONCURRENCY", cfg.Image.DecodeConcurrency); err != nil {
		return Config{}, err
	}

	if cfg.Image.ProcessingTimeout, err = getEnvDuration("IMAGE_PROCESSING_TIMEOUT", cfg.Image.ProcessingTimeout); err != nil {
		return Config{}, err
	}

	if cfg.Image.NormalizedMaxEdge, err = getEnvInt("IMAGE_NORMALIZED_MAX_EDGE", cfg.Image.NormalizedMaxEdge); err != nil {
		return Config{}, err
	}

	if err := cfg.Validate(); err != nil {
		return Config{}, fmt.Errorf("invalid configuration: %w", err)
	}

	return cfg, nil
}

func (c Config) Validate() error {
	if strings.TrimSpace(c.App.Name) == "" {
		return fmt.Errorf("APP_NAME cannot be empty")
	}

	switch c.App.Environment {
	case "development", "test", "production":
	default:
		return fmt.Errorf("APP_ENV must be development, test, or production")
	}

	if c.HTTP.Port < 1 || c.HTTP.Port > 65535 {
		return fmt.Errorf("HTTP_PORT must be between 1 and 65535")
	}

	if c.HTTP.ReadTimeout <= 0 ||
		c.HTTP.WriteTimeout <= 0 ||
		c.HTTP.IdleTimeout <= 0 ||
		c.HTTP.ShutdownTimeout <= 0 {
		return fmt.Errorf("HTTP timeouts must be greater than zero")
	}

	if err := validateDatabaseURL(c.Database.URL); err != nil {
		return err
	}

	if c.Database.MaxOpenConns <= 0 {
		return fmt.Errorf("DB_MAX_OPEN_CONNS must be greater than zero")
	}

	if c.Database.MaxIdleConns < 0 {
		return fmt.Errorf("DB_MAX_IDLE_CONNS cannot be negative")
	}

	if c.Database.MaxIdleConns > c.Database.MaxOpenConns {
		return fmt.Errorf("DB_MAX_IDLE_CONNS cannot exceed DB_MAX_OPEN_CONNS")
	}

	if c.Database.ConnMaxLifetime <= 0 {
		return fmt.Errorf("DB_CONN_MAX_LIFETIME must be greater than zero")
	}

	if strings.TrimSpace(c.Storage.LocalRoot) == "" {
		return fmt.Errorf("STORAGE_LOCAL_ROOT cannot be empty")
	}

	if c.Upload.MaxBytes <= 0 {
		return fmt.Errorf("UPLOAD_MAX_BYTES must be greater than zero")
	}

	if c.Image.MaxWidth <= 0 || c.Image.MaxHeight <= 0 {
		return fmt.Errorf("image dimensions must be greater than zero")
	}

	if c.Image.MaxPixels <= 0 {
		return fmt.Errorf("IMAGE_MAX_PIXELS must be greater than zero")
	}

	if int64(c.Image.MaxWidth)*int64(c.Image.MaxHeight) < c.Image.MaxPixels {
		return fmt.Errorf("IMAGE_MAX_PIXELS cannot exceed the maximum dimension area")
	}

	if c.Image.DecodeConcurrency <= 0 {
		return fmt.Errorf("IMAGE_DECODE_CONCURRENCY must be greater than zero")
	}

	if c.Image.ProcessingTimeout <= 0 {
		return fmt.Errorf("IMAGE_PROCESSING_TIMEOUT must be greater than zero")
	}

	if c.Image.NormalizedMaxEdge <= 0 {
		return fmt.Errorf("IMAGE_NORMALIZED_MAX_EDGE must be greater than zero")
	}

	if c.Image.NormalizedMaxEdge > c.Image.MaxWidth ||
		c.Image.NormalizedMaxEdge > c.Image.MaxHeight {
		return fmt.Errorf("IMAGE_NORMALIZED_MAX_EDGE cannot exceed image dimensions")
	}

	return nil
}

func validateDatabaseURL(rawURL string) error {
	if strings.TrimSpace(rawURL) == "" {
		return fmt.Errorf("DATABASE_URL is required")
	}

	parsed, err := url.Parse(rawURL)
	if err != nil {
		return fmt.Errorf("DATABASE_URL is invalid: %w", err)
	}

	if parsed.Scheme != "postgres" && parsed.Scheme != "postgresql" {
		return fmt.Errorf("DATABASE_URL must use postgres or postgresql scheme")
	}

	if parsed.Host == "" {
		return fmt.Errorf("DATABASE_URL must contain a database host")
	}

	if strings.Trim(parsed.Path, "/") == "" {
		return fmt.Errorf("DATABASE_URL must contain a database name")
	}

	return nil
}

func getEnv(key, fallback string) string {
	value, exists := os.LookupEnv(key)
	if !exists || strings.TrimSpace(value) == "" {
		return fallback
	}

	return strings.TrimSpace(value)
}

func getEnvInt(key string, fallback int) (int, error) {
	value, exists := os.LookupEnv(key)
	if !exists || strings.TrimSpace(value) == "" {
		return fallback, nil
	}

	parsed, err := strconv.Atoi(strings.TrimSpace(value))
	if err != nil {
		return 0, fmt.Errorf("%s must be an integer: %w", key, err)
	}

	return parsed, nil
}

func getEnvInt64(key string, fallback int64) (int64, error) {
	value, exists := os.LookupEnv(key)
	if !exists || strings.TrimSpace(value) == "" {
		return fallback, nil
	}

	parsed, err := strconv.ParseInt(strings.TrimSpace(value), 10, 64)
	if err != nil {
		return 0, fmt.Errorf("%s must be an integer: %w", key, err)
	}

	return parsed, nil
}

func getEnvDuration(key string, fallback time.Duration) (time.Duration, error) {
	value, exists := os.LookupEnv(key)
	if !exists || strings.TrimSpace(value) == "" {
		return fallback, nil
	}

	parsed, err := time.ParseDuration(strings.TrimSpace(value))
	if err != nil {
		return 0, fmt.Errorf("%s has an invalid duration: %w", key, err)
	}

	return parsed, nil
}
