package config

import "testing"

func TestLoadPostsConfigDefaultsToLive(t *testing.T) {
	t.Setenv("POSTS_MODE", "")
	t.Setenv("POSTS_MOCK_SCENARIO", "")

	cfg, err := LoadPostsConfig("development")
	if err != nil {
		t.Fatal(err)
	}
	if cfg.Mode != PostsModeLive {
		t.Fatalf("mode = %q, want %q", cfg.Mode, PostsModeLive)
	}
	if cfg.MockScenario != "" {
		t.Fatalf("mock scenario = %q, want empty", cfg.MockScenario)
	}
}

func TestLoadPostsConfigMockDefaultsToAccept(t *testing.T) {
	t.Setenv("POSTS_MODE", "mock")
	t.Setenv("POSTS_MOCK_SCENARIO", "")

	cfg, err := LoadPostsConfig("development")
	if err != nil {
		t.Fatal(err)
	}
	if cfg.Mode != PostsModeMock || cfg.MockScenario != PostsMockAccept {
		t.Fatalf("config = %+v, want mock/ACCEPT", cfg)
	}
}

func TestLoadPostsConfigRejectsMockOutsideDevelopment(t *testing.T) {
	t.Setenv("POSTS_MODE", "mock")
	t.Setenv("POSTS_MOCK_SCENARIO", "ACCEPT")

	if _, err := LoadPostsConfig("production"); err == nil {
		t.Fatal("expected mock mode to be rejected outside development")
	}
}

func TestLoadPostsConfigRejectsScenarioWithoutMockMode(t *testing.T) {
	t.Setenv("POSTS_MODE", "live")
	t.Setenv("POSTS_MOCK_SCENARIO", "REVIEW")

	if _, err := LoadPostsConfig("development"); err == nil {
		t.Fatal("expected scenario to require POSTS_MODE=mock")
	}
}

func TestLoadPostsConfigRejectsUnknownScenario(t *testing.T) {
	t.Setenv("POSTS_MODE", "mock")
	t.Setenv("POSTS_MOCK_SCENARIO", "SOMETHING")

	if _, err := LoadPostsConfig("development"); err == nil {
		t.Fatal("expected unknown scenario to be rejected")
	}
}
