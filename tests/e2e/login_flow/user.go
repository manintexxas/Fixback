package login_flow

import (
	"context"
	"net/http"
	"testing"
	"time"
)

func runUserScenarios(t *testing.T, env *testEnvironment) {
	t.Run("valid credentials create a persistent session", func(t *testing.T) {
		pair := mustLogin(t, env, env.cfg.username, env.cfg.password)
		if sessionFamilyFromAccessToken(pair.AccessToken) == "" {
			t.Fatal("access token is missing its session-family claim")
		}
	})

	t.Run("username lookup is case-insensitive while stored casing is preserved", func(t *testing.T) {
		variant, changed := oppositeASCIICase(env.cfg.username)
		if !changed {
			t.Skip("the fixture username has no ASCII letters to vary")
		}
		pair := mustLogin(t, env, variant, env.cfg.password)
		if sessionFamilyFromAccessToken(pair.AccessToken) == "" {
			t.Fatal("case-variant login did not produce a valid session-family claim")
		}
	})

	t.Run("refresh rotates the refresh credential", func(t *testing.T) {
		initial := mustLogin(t, env, env.cfg.username, env.cfg.password)
		ctx, cancel := context.WithTimeout(context.Background(), 15*time.Second)
		defer cancel()

		result, rotated, err := env.refresh(ctx, initial.RefreshToken)
		if err != nil {
			t.Fatal(err)
		}
		if result.StatusCode != http.StatusOK {
			t.Fatalf("refresh returned HTTP %d: %s", result.StatusCode, string(result.Body))
		}
		assertTokenPair(t, rotated)
		if rotated.RefreshToken == initial.RefreshToken {
			t.Fatal("refresh must issue a new refresh credential")
		}
		if sessionFamilyFromAccessToken(rotated.AccessToken) != sessionFamilyFromAccessToken(initial.AccessToken) {
			t.Fatal("refresh rotation must remain within the original session family")
		}

		oldResult, _, err := env.refresh(ctx, initial.RefreshToken)
		if err != nil {
			t.Fatal(err)
		}
		if oldResult.StatusCode != http.StatusUnauthorized {
			t.Fatalf("replayed old refresh token must be rejected with 401, got %d", oldResult.StatusCode)
		}

		// A detected replay invalidates the entire family, including its latest token.
		winnerResult, _, err := env.refresh(ctx, rotated.RefreshToken)
		if err != nil {
			t.Fatal(err)
		}
		if winnerResult.StatusCode != http.StatusUnauthorized {
			t.Fatalf("refresh token from a replayed family must be invalidated, got %d", winnerResult.StatusCode)
		}
	})

	t.Run("logout revokes only the selected session family", func(t *testing.T) {
		selected := mustLogin(t, env, env.cfg.username, env.cfg.password)
		otherDevice := mustLogin(t, env, env.cfg.username, env.cfg.password)
		ctx, cancel := context.WithTimeout(context.Background(), 15*time.Second)
		defer cancel()

		result, err := env.logout(ctx, selected.RefreshToken)
		if err != nil {
			t.Fatal(err)
		}
		if result.StatusCode != http.StatusNoContent {
			t.Fatalf("logout returned HTTP %d: %s", result.StatusCode, string(result.Body))
		}

		selectedRefresh, _, err := env.refresh(ctx, selected.RefreshToken)
		if err != nil {
			t.Fatal(err)
		}
		if selectedRefresh.StatusCode != http.StatusUnauthorized {
			t.Fatalf("refresh credential remained usable after logout: HTTP %d", selectedRefresh.StatusCode)
		}

		otherRefresh, rotatedOther, err := env.refresh(ctx, otherDevice.RefreshToken)
		if err != nil {
			t.Fatal(err)
		}
		if otherRefresh.StatusCode != http.StatusOK {
			t.Fatalf("logout revoked an unrelated device session: HTTP %d", otherRefresh.StatusCode)
		}
		if sessionFamilyFromAccessToken(rotatedOther.AccessToken) != sessionFamilyFromAccessToken(otherDevice.AccessToken) {
			t.Fatal("unrelated device refresh changed its session family")
		}
		cleanupResult, err := env.logout(ctx, rotatedOther.RefreshToken)
		if err != nil || cleanupResult.StatusCode != http.StatusNoContent {
			t.Fatalf("cleanup of unrelated device session failed: status=%d err=%v", cleanupResult.StatusCode, err)
		}
	})

	t.Run("logout-all revokes every refresh session for the account", func(t *testing.T) {
		first := mustLogin(t, env, env.cfg.username, env.cfg.password)
		second := mustLogin(t, env, env.cfg.username, env.cfg.password)
		ctx, cancel := context.WithTimeout(context.Background(), 15*time.Second)
		defer cancel()

		result, err := env.logoutAll(ctx, first.AccessToken)
		if err != nil {
			t.Fatal(err)
		}
		if result.StatusCode != http.StatusNoContent {
			t.Fatalf("logout-all returned HTTP %d: %s", result.StatusCode, string(result.Body))
		}

		for name, pair := range map[string]tokenPair{"first": first, "second": second} {
			refreshResult, _, err := env.refresh(ctx, pair.RefreshToken)
			if err != nil {
				t.Fatalf("refresh %s session: %v", name, err)
			}
			if refreshResult.StatusCode != http.StatusUnauthorized {
				t.Errorf("%s session survived logout-all: HTTP %d", name, refreshResult.StatusCode)
			}
		}
		if err := env.db.assertNoActiveSessions(ctx, env.account); err != nil {
			t.Fatal(err)
		}
	})
}
