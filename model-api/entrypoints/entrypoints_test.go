package entrypoints

import (
	"testing"
	"time"
)

func TestConstructIndependentEntryPoints(t *testing.T) {
	cfg := Config{
		Model1: ProviderConfig{Provider: "gemini", Model: "gemini-test", APIKey: "gemini-key", Timeout: 30 * time.Second},
		Model2: ProviderConfig{Provider: "groq", Model: "openai/gpt-oss-20b", APIKey: "groq-key", Timeout: 30 * time.Second},
		RequestTimeout: 60 * time.Second, MaxRetries: 1, OutputLocale: "id-ID",
	}
	if _, err := NewModel1(cfg, nil); err != nil { t.Fatalf("NewModel1: %v", err) }
	if _, err := NewModel2(cfg, nil); err != nil { t.Fatalf("NewModel2: %v", err) }
	if _, err := NewHandler(cfg, nil); err != nil { t.Fatalf("NewHandler: %v", err) }
}

func TestModel1AndModel2ConfigCanBeValidatedSeparately(t *testing.T) {
	cfg := Config{
		Model1: ProviderConfig{Provider: "gemini", Model: "gemini-test", APIKey: "gemini-key", Timeout: 30 * time.Second},
		Model2: ProviderConfig{Provider: "groq", Model: "openai/gpt-oss-20b", Timeout: 30 * time.Second},
		RequestTimeout: 60 * time.Second, OutputLocale: "id-ID",
	}
	if _, err := NewModel1(cfg, nil); err != nil { t.Fatalf("Model 1 should not require Model 2 API key: %v", err) }
	if _, err := NewModel2(cfg, nil); err == nil { t.Fatal("Model 2 must require its API key") }
}
