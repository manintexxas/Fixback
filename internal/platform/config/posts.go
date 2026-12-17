package config

import (
	"fmt"
	"os"
	"strings"
)

type PostsMode string

const (
	PostsModeLive PostsMode = "live"
	PostsModeMock PostsMode = "mock"
)

type PostsMockScenario string

const (
	PostsMockAccept    PostsMockScenario = "ACCEPT"
	PostsMockReview    PostsMockScenario = "REVIEW"
	PostsMockReject    PostsMockScenario = "REJECT"
	PostsMockEarlyExit PostsMockScenario = "EARLY_EXIT"
)

type PostsConfig struct {
	Mode         PostsMode
	MockScenario PostsMockScenario
}

// LoadPostsConfig enables the in-memory mock only when it is explicitly
// selected in development. Missing AI credentials never switch modes.
func LoadPostsConfig(appEnvironment string) (PostsConfig, error) {
	modeValue := strings.ToLower(strings.TrimSpace(envValue("POSTS_MODE", string(PostsModeLive))))
	mode := PostsMode(modeValue)
	if mode != PostsModeLive && mode != PostsModeMock {
		return PostsConfig{}, fmt.Errorf("POSTS_MODE must be live or mock")
	}

	scenarioWasSet := false
	if raw, exists := os.LookupEnv("POSTS_MOCK_SCENARIO"); exists && strings.TrimSpace(raw) != "" {
		scenarioWasSet = true
	}

	if mode == PostsModeLive {
		if scenarioWasSet {
			return PostsConfig{}, fmt.Errorf("POSTS_MOCK_SCENARIO requires POSTS_MODE=mock")
		}
		return PostsConfig{Mode: PostsModeLive}, nil
	}

	if strings.ToLower(strings.TrimSpace(appEnvironment)) != "development" {
		return PostsConfig{}, fmt.Errorf("POSTS_MODE=mock is only allowed when APP_ENV=development")
	}

	scenarioValue := strings.ToUpper(strings.TrimSpace(envValue("POSTS_MOCK_SCENARIO", string(PostsMockAccept))))
	scenario := PostsMockScenario(scenarioValue)
	switch scenario {
	case PostsMockAccept, PostsMockReview, PostsMockReject, PostsMockEarlyExit:
	default:
		return PostsConfig{}, fmt.Errorf("POSTS_MOCK_SCENARIO must be ACCEPT, REVIEW, REJECT, or EARLY_EXIT")
	}

	return PostsConfig{
		Mode:         PostsModeMock,
		MockScenario: scenario,
	}, nil
}

func envValue(key, fallback string) string {
	if value, exists := os.LookupEnv(key); exists && strings.TrimSpace(value) != "" {
		return strings.TrimSpace(value)
	}
	return fallback
}
