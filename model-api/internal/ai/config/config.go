package config

import (
	"fmt"
	"os"
	"strconv"
	"strings"
	"time"
)

// ProviderConfig contains settings for one model adapter. APIKey is sensitive
// and must never be included in logs or formatted configuration dumps.
type ProviderConfig struct {
	Provider string
	Model    string
	APIKey   string
	Timeout  time.Duration
}

type Config struct {
	Model1         ProviderConfig
	Model2         ProviderConfig
	RequestTimeout time.Duration
	MaxRetries     int
	OutputLocale   string
}

type lookupFunc func(string) (string, bool)

// Load reads process environment variables. It does not require API keys at
// startup so model-specific entry points can be configured independently.
func Load() (Config, error) {
	return load(os.LookupEnv)
}

// load is separated from os.LookupEnv to make configuration tests deterministic.
func load(lookup lookupFunc) (Config, error) {
	model1Provider := stringValue(lookup, "MODEL1_PROVIDER", "gemini")
	model1Key := firstValue(lookup, "MODEL1_API_KEY", "GEMINI_API_KEY")
	model1Name := firstValue(lookup, "MODEL1_MODEL", "GEMINI_MODEL")
	if model1Name == "" {
		model1Name = "gemini-3.8-flash"
	}

	model2Provider := stringValue(lookup, "MODEL2_PROVIDER", "groq")
	model2Key := firstValue(lookup, "MODEL2_API_KEY", "GROQ_API_KEY")
	model2Name := firstValue(lookup, "MODEL2_MODEL", "GROQ_MODEL")
	if model2Name == "" {
		model2Name = "openai/gpt-oss-20b"
	}

	model1Timeout, err := durationSeconds(lookup, "MODEL1_TIMEOUT_SECONDS", "GEMINI_TIMEOUT_SECONDS", 90)
	if err != nil {
		return Config{}, err
	}
	model2Timeout, err := durationSeconds(lookup, "MODEL2_TIMEOUT_SECONDS", "GROQ_TIMEOUT_SECONDS", 30)
	if err != nil {
		return Config{}, err
	}
	requestTimeout, err := durationSeconds(lookup, "AI_HANDLER_TIMEOUT_SECONDS", "", 120)
	if err != nil {
		return Config{}, err
	}
	maxRetries, err := intValue(lookup, "AI_MAX_RETRIES", 1)
	if err != nil {
		return Config{}, err
	}
	if maxRetries < 0 || maxRetries > 3 {
		return Config{}, fmt.Errorf("AI_MAX_RETRIES must be between 0 and 3")
	}

	cfg := Config{
		Model1: ProviderConfig{
			Provider: strings.ToLower(strings.TrimSpace(model1Provider)),
			Model:    strings.TrimSpace(model1Name),
			APIKey:   strings.TrimSpace(model1Key),
			Timeout:  model1Timeout,
		},
		Model2: ProviderConfig{
			Provider: strings.ToLower(strings.TrimSpace(model2Provider)),
			Model:    strings.TrimSpace(model2Name),
			APIKey:   strings.TrimSpace(model2Key),
			Timeout:  model2Timeout,
		},
		RequestTimeout: requestTimeout,
		MaxRetries:     maxRetries,
		OutputLocale:   stringValue(lookup, "AI_OUTPUT_LOCALE", "id-ID"),
	}

	if cfg.Model1.Provider == "" || cfg.Model1.Model == "" {
		return Config{}, fmt.Errorf("MODEL1_PROVIDER and MODEL1_MODEL must not be empty")
	}
	if cfg.Model2.Provider == "" || cfg.Model2.Model == "" {
		return Config{}, fmt.Errorf("MODEL2_PROVIDER and MODEL2_MODEL must not be empty")
	}
	if strings.TrimSpace(cfg.OutputLocale) == "" {
		return Config{}, fmt.Errorf("AI_OUTPUT_LOCALE must not be empty")
	}
	return cfg, nil
}

// ValidateModel1 and ValidateModel2 intentionally validate credentials
// separately; independent model entry points must not require the other key.
func (c Config) ValidateModel1() error { return validateProvider("MODEL1", c.Model1) }
func (c Config) ValidateModel2() error { return validateProvider("MODEL2", c.Model2) }

func validateProvider(name string, provider ProviderConfig) error {
	if strings.TrimSpace(provider.APIKey) == "" {
		return fmt.Errorf("%s API key is not configured", name)
	}
	if strings.TrimSpace(provider.Provider) == "" || strings.TrimSpace(provider.Model) == "" {
		return fmt.Errorf("%s provider and model are required", name)
	}
	if provider.Timeout <= 0 {
		return fmt.Errorf("%s timeout must be greater than zero", name)
	}
	return nil
}

func stringValue(lookup lookupFunc, key, fallback string) string {
	if value, ok := lookup(key); ok && strings.TrimSpace(value) != "" {
		return strings.TrimSpace(value)
	}
	return fallback
}

func firstValue(lookup lookupFunc, keys ...string) string {
	for _, key := range keys {
		if value, ok := lookup(key); ok && strings.TrimSpace(value) != "" {
			return strings.TrimSpace(value)
		}
	}
	return ""
}

func durationSeconds(lookup lookupFunc, primary, legacy string, fallback int) (time.Duration, error) {
	value := ""
	if primary != "" {
		value = firstValue(lookup, primary)
	}
	if value == "" && legacy != "" {
		value = firstValue(lookup, legacy)
	}
	if value == "" {
		return time.Duration(fallback) * time.Second, nil
	}
	seconds, err := strconv.Atoi(value)
	if err != nil {
		return 0, fmt.Errorf("%s must be an integer number of seconds", primary)
	}
	if seconds <= 0 {
		return 0, fmt.Errorf("%s must be greater than zero", primary)
	}
	return time.Duration(seconds) * time.Second, nil
}

func intValue(lookup lookupFunc, key string, fallback int) (int, error) {
	value := firstValue(lookup, key)
	if value == "" {
		return fallback, nil
	}
	parsed, err := strconv.Atoi(value)
	if err != nil {
		return 0, fmt.Errorf("%s must be an integer", key)
	}
	return parsed, nil
}
