package bootstrap

import (
	"strings"
	"testing"

	"FB/internal/platform/config"
)

func TestNewPostAnalysisHandlerMockDoesNotRequireAIKeys(t *testing.T) {
	for _, key := range []string{
		"MODEL1_API_KEY",
		"GEMINI_API_KEY",
		"MODEL2_API_KEY",
		"GROQ_API_KEY",
	} {
		t.Setenv(key, "")
	}

	service, err := NewPostService(
		nil,
		config.StorageConfig{},
		config.PostsConfig{
			Mode:         config.PostsModeMock,
			MockScenario: config.PostsMockAccept,
		},
	)
	if err != nil {
		t.Fatalf("NewPostService(mock) error = %v", err)
	}

	authConfig := config.AuthConfig{
		JWTSigningKey: []byte(strings.Repeat("k", 32)),
	}
	handler, err := NewPostAnalysisHandler(
		authConfig,
		nil,
		service,
		config.PostsConfig{
			Mode:         config.PostsModeMock,
			MockScenario: config.PostsMockAccept,
		},
	)
	if err != nil {
		t.Fatalf("NewPostAnalysisHandler(mock) must not require provider keys: %v", err)
	}
	if handler == nil {
		t.Fatal("NewPostAnalysisHandler(mock) returned a nil handler")
	}
}
