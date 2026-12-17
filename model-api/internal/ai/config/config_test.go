package config

import (
	"testing"
	"time"
)

func lookup(values map[string]string) lookupFunc {
	return func(key string) (string, bool) {
		value, ok := values[key]
		return value, ok
	}
}

func TestLoadUsesLegacyProviderVariablesAndDefaults(t *testing.T) {
	cfg, err := load(lookup(map[string]string{
		"GEMINI_API_KEY": "gemini-test",
		"GROQ_API_KEY":   "groq-test",
	}))
	if err != nil {
		t.Fatalf("load config: %v", err)
	}
	if cfg.Model1.Provider != "gemini" || cfg.Model2.Provider != "groq" {
		t.Fatalf("unexpected providers: %#v", cfg)
	}
	if cfg.Model1.Timeout != 90*time.Second || cfg.Model2.Timeout != 30*time.Second {
		t.Fatalf("unexpected provider timeouts: %#v", cfg)
	}
	if err := cfg.ValidateModel1(); err != nil {
		t.Fatalf("model 1 config should be valid: %v", err)
	}
	if err := cfg.ValidateModel2(); err != nil {
		t.Fatalf("model 2 config should be valid: %v", err)
	}
}

func TestModelProviderCredentialsAreIndependent(t *testing.T) {
	cfg, err := load(lookup(map[string]string{"MODEL1_API_KEY": "only-model-1"}))
	if err != nil {
		t.Fatalf("load config: %v", err)
	}
	if err := cfg.ValidateModel1(); err != nil {
		t.Fatalf("model 1 should validate: %v", err)
	}
	if err := cfg.ValidateModel2(); err == nil {
		t.Fatal("model 2 must require its own API key")
	}
}

func TestLoadRejectsInvalidTimeout(t *testing.T) {
	_, err := load(lookup(map[string]string{"MODEL1_TIMEOUT_SECONDS": "0"}))
	if err == nil {
		t.Fatal("expected invalid timeout to fail")
	}
}

func TestLoadRejectsExcessiveRetries(t *testing.T) {
	_, err := load(lookup(map[string]string{"AI_MAX_RETRIES": "4"}))
	if err == nil {
		t.Fatal("expected excessive retries to fail")
	}
}
