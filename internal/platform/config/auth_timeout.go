package config

import (
	"fmt"
	"time"
)

const defaultAuthRequestTimeout = 8 * time.Second

type AuthTimeoutConfig struct {
	RequestTimeout time.Duration
}

func DefaultAuthTimeoutConfig() AuthTimeoutConfig {
	return AuthTimeoutConfig{
		RequestTimeout: defaultAuthRequestTimeout,
	}
}

func LoadAuthTimeoutConfig() (AuthTimeoutConfig, error) {
	cfg := DefaultAuthTimeoutConfig()

	requestTimeout, err := getEnvDuration(
		"AUTH_REQUEST_TIMEOUT",
		cfg.RequestTimeout,
	)
	if err != nil {
		return AuthTimeoutConfig{}, err
	}

	cfg.RequestTimeout = requestTimeout

	if err := cfg.Validate(); err != nil {
		return AuthTimeoutConfig{}, err
	}

	return cfg, nil
}

func (c AuthTimeoutConfig) Validate() error {
	if c.RequestTimeout <= 0 {
		return fmt.Errorf(
			"AUTH_REQUEST_TIMEOUT must be greater than zero",
		)
	}

	return nil
}

// ValidateHTTPWriteTimeout ensures net/http does not terminate the response
// before the authentication handler's own deadline can produce a response.
func (c AuthTimeoutConfig) ValidateHTTPWriteTimeout(
	writeTimeout time.Duration,
) error {
	if err := c.Validate(); err != nil {
		return err
	}

	if writeTimeout <= c.RequestTimeout {
		return fmt.Errorf(
			"HTTP_WRITE_TIMEOUT (%s) must exceed AUTH_REQUEST_TIMEOUT (%s)",
			writeTimeout,
			c.RequestTimeout,
		)
	}

	return nil
}

// ValidateShutdownTimeout ensures graceful shutdown has enough time for an
// in-flight authentication request to reach its own deadline.
func (c AuthTimeoutConfig) ValidateShutdownTimeout(
	shutdownTimeout time.Duration,
) error {
	if err := c.Validate(); err != nil {
		return err
	}

	if shutdownTimeout <= c.RequestTimeout {
		return fmt.Errorf(
			"HTTP_SHUTDOWN_TIMEOUT (%s) must exceed AUTH_REQUEST_TIMEOUT (%s)",
			shutdownTimeout,
			c.RequestTimeout,
		)
	}

	return nil
}
