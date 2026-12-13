package login_flow

import (
	"context"
	"net/http"
	"sync"
	"testing"
	"time"
)

type concurrentResult struct {
	status int
	pair   tokenPair
	err    error
}

func runConcurrencyScenarios(t *testing.T, env *testEnvironment) {
	t.Run("parallel successful logins create distinct session families", func(t *testing.T) {
		const workers = 4
		ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
		defer cancel()

		results := runConcurrent(workers, func() concurrentResult {
			result, pair, err := env.login(ctx, env.cfg.username, env.cfg.password)
			return concurrentResult{status: result.StatusCode, pair: pair, err: err}
		})

		families := make(map[string]struct{}, workers)
		for index, result := range results {
			if result.err != nil {
				t.Errorf("login worker %d: %v", index, result.err)
				continue
			}
			if result.status != http.StatusOK {
				t.Errorf("login worker %d returned HTTP %d", index, result.status)
				continue
			}
			familyID := sessionFamilyFromAccessToken(result.pair.AccessToken)
			if familyID == "" {
				t.Errorf("login worker %d returned no session family", index)
				continue
			}
			if _, exists := families[familyID]; exists {
				t.Errorf("parallel login workers shared session family %s", familyID)
			}
			families[familyID] = struct{}{}
		}
		if len(families) != workers {
			t.Fatalf("expected %d distinct session families, got %d", workers, len(families))
		}
	})

	t.Run("concurrent refresh of one credential has one winner", func(t *testing.T) {
		initial := mustLogin(t, env, env.cfg.username, env.cfg.password)
		ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
		defer cancel()

		results := runConcurrent(2, func() concurrentResult {
			result, pair, err := env.refresh(ctx, initial.RefreshToken)
			return concurrentResult{status: result.StatusCode, pair: pair, err: err}
		})

		var successes []tokenPair
		unauthorized := 0
		for index, result := range results {
			if result.err != nil {
				t.Errorf("refresh worker %d: %v", index, result.err)
				continue
			}
			switch result.status {
			case http.StatusOK:
				successes = append(successes, result.pair)
			case http.StatusUnauthorized:
				unauthorized++
			default:
				t.Errorf("refresh worker %d returned unexpected HTTP %d", index, result.status)
			}
		}
		if len(successes) != 1 || unauthorized != 1 {
			t.Fatalf("expected exactly one refresh winner and one rejection; successes=%d unauthorized=%d", len(successes), unauthorized)
		}

		// Reuse detection must revoke the family, so the winning successor is no longer refreshable.
		result, _, err := env.refresh(ctx, successes[0].RefreshToken)
		if err != nil {
			t.Fatal(err)
		}
		if result.StatusCode != http.StatusUnauthorized {
			t.Fatalf("replay detection did not revoke the winning refresh token: HTTP %d", result.StatusCode)
		}
	})
}

func runConcurrent(count int, operation func() concurrentResult) []concurrentResult {
	start := make(chan struct{})
	results := make([]concurrentResult, count)
	var waitGroup sync.WaitGroup
	waitGroup.Add(count)

	for index := 0; index < count; index++ {
		go func(index int) {
			defer waitGroup.Done()
			<-start
			results[index] = operation()
		}(index)
	}

	close(start)
	waitGroup.Wait()
	return results
}
