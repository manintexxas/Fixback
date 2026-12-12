package config

import (
	"fmt"
	"time"
)

type LoginRateLimitConfig struct {
	PairLimit    int
	PairWindow   time.Duration
	PairCooldown time.Duration

	IPLimit        int
	IPWindow       time.Duration
	IPBaseCooldown time.Duration
	IPMaxCooldown  time.Duration

	IPEscalationReset time.Duration

	CleanupInterval time.Duration
	MaxEntries      int
}

func DefaultLoginRateLimitConfig() LoginRateLimitConfig {
	return LoginRateLimitConfig{
		PairLimit:    5,
		PairWindow:   60 * time.Second,
		PairCooldown: 30 * time.Second,

		IPLimit:        20,
		IPWindow:       60 * time.Second,
		IPBaseCooldown: 30 * time.Second,
		IPMaxCooldown:  30 * time.Minute,

		IPEscalationReset: 24 * time.Hour,

		CleanupInterval: time.Minute,
		MaxEntries:      100_000,
	}
}

func LoadLoginRateLimitConfig() (LoginRateLimitConfig, error) {
	cfg := DefaultLoginRateLimitConfig()

	var err error

	if cfg.PairLimit, err = getEnvInt(
		"AUTH_LOGIN_PAIR_LIMIT",
		cfg.PairLimit,
	); err != nil {
		return LoginRateLimitConfig{}, err
	}

	if cfg.PairWindow, err = getEnvDuration(
		"AUTH_LOGIN_PAIR_WINDOW",
		cfg.PairWindow,
	); err != nil {
		return LoginRateLimitConfig{}, err
	}

	if cfg.PairCooldown, err = getEnvDuration(
		"AUTH_LOGIN_PAIR_COOLDOWN",
		cfg.PairCooldown,
	); err != nil {
		return LoginRateLimitConfig{}, err
	}

	if cfg.IPLimit, err = getEnvInt(
		"AUTH_LOGIN_IP_LIMIT",
		cfg.IPLimit,
	); err != nil {
		return LoginRateLimitConfig{}, err
	}

	if cfg.IPWindow, err = getEnvDuration(
		"AUTH_LOGIN_IP_WINDOW",
		cfg.IPWindow,
	); err != nil {
		return LoginRateLimitConfig{}, err
	}

	if cfg.IPBaseCooldown, err = getEnvDuration(
		"AUTH_LOGIN_IP_BASE_COOLDOWN",
		cfg.IPBaseCooldown,
	); err != nil {
		return LoginRateLimitConfig{}, err
	}

	if cfg.IPMaxCooldown, err = getEnvDuration(
		"AUTH_LOGIN_IP_MAX_COOLDOWN",
		cfg.IPMaxCooldown,
	); err != nil {
		return LoginRateLimitConfig{}, err
	}

	if cfg.IPEscalationReset, err = getEnvDuration(
		"AUTH_LOGIN_IP_ESCALATION_RESET",
		cfg.IPEscalationReset,
	); err != nil {
		return LoginRateLimitConfig{}, err
	}

	if cfg.CleanupInterval, err = getEnvDuration(
		"AUTH_LOGIN_RATE_LIMIT_CLEANUP_INTERVAL",
		cfg.CleanupInterval,
	); err != nil {
		return LoginRateLimitConfig{}, err
	}

	if cfg.MaxEntries, err = getEnvInt(
		"AUTH_LOGIN_RATE_LIMIT_MAX_ENTRIES",
		cfg.MaxEntries,
	); err != nil {
		return LoginRateLimitConfig{}, err
	}

	if err := cfg.Validate(); err != nil {
		return LoginRateLimitConfig{}, fmt.Errorf(
			"invalid login rate limit configuration: %w",
			err,
		)
	}

	return cfg, nil
}

func (c LoginRateLimitConfig) Validate() error {
	if c.PairLimit <= 0 {
		return fmt.Errorf("AUTH_LOGIN_PAIR_LIMIT must be greater than zero")
	}
	if c.PairWindow <= 0 {
		return fmt.Errorf("AUTH_LOGIN_PAIR_WINDOW must be greater than zero")
	}
	if c.PairCooldown <= 0 {
		return fmt.Errorf("AUTH_LOGIN_PAIR_COOLDOWN must be greater than zero")
	}

	if c.IPLimit <= 0 {
		return fmt.Errorf("AUTH_LOGIN_IP_LIMIT must be greater than zero")
	}
	if c.IPWindow <= 0 {
		return fmt.Errorf("AUTH_LOGIN_IP_WINDOW must be greater than zero")
	}
	if c.IPBaseCooldown <= 0 {
		return fmt.Errorf("AUTH_LOGIN_IP_BASE_COOLDOWN must be greater than zero")
	}
	if c.IPMaxCooldown < c.IPBaseCooldown {
		return fmt.Errorf("AUTH_LOGIN_IP_MAX_COOLDOWN cannot be below base cooldown")
	}

	if c.IPEscalationReset <= 0 {
		return fmt.Errorf("AUTH_LOGIN_IP_ESCALATION_RESET must be greater than zero")
	}
	if c.CleanupInterval <= 0 {
		return fmt.Errorf("AUTH_LOGIN_RATE_LIMIT_CLEANUP_INTERVAL must be greater than zero")
	}
	if c.MaxEntries < 2 {
		return fmt.Errorf("AUTH_LOGIN_RATE_LIMIT_MAX_ENTRIES must be at least two")
	}

	return nil
}
