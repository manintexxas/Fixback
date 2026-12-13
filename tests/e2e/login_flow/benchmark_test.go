package login_flow

import (
	"context"
	"net/http"
	"testing"
	"time"
)

// BenchmarkLoginSessionLifecycle measures an end-to-end login followed by logout.
// Run only against the dedicated test database and an isolated API process.
func BenchmarkLoginSessionLifecycle(b *testing.B) {
	testConfig, err := loadSuiteConfig()
	if err != nil {
		b.Fatal(err)
	}
	ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	defer cancel()
	db, err := openPostgresAudit(ctx, testConfig.databaseURL)
	if err != nil {
		b.Fatal(err)
	}
	defer db.close(context.Background())
	if _, err := db.findActiveUser(ctx, testConfig.username); err != nil {
		b.Fatal(err)
	}

	env := &testEnvironment{cfg: testConfig, client: newHTTPClient(), db: db, familyIDs: make(map[string]struct{}), rawSecrets: make(map[string]struct{}), rawRefreshTokens: make(map[string]struct{})}
	defer func() {
		if transport, ok := env.client.Transport.(*http.Transport); ok {
			transport.CloseIdleConnections()
		}
	}()

	b.ReportAllocs()
	b.ResetTimer()
	for index := 0; index < b.N; index++ {
		requestContext, requestCancel := context.WithTimeout(context.Background(), 20*time.Second)
		_, pair, err := env.loginUntracked(requestContext, testConfig.username, testConfig.password)
		if err != nil {
			requestCancel()
			b.Fatal(err)
		}
		logoutResult, err := env.logout(requestContext, pair.RefreshToken)
		requestCancel()
		if err != nil {
			b.Fatal(err)
		}
		if logoutResult.StatusCode != http.StatusNoContent {
			b.Fatalf("benchmark cleanup logout returned HTTP %d", logoutResult.StatusCode)
		}
	}
}

// BenchmarkRefreshRotation measures one successful refresh-token rotation per iteration.
func BenchmarkRefreshRotation(b *testing.B) {
	testConfig, err := loadSuiteConfig()
	if err != nil {
		b.Fatal(err)
	}
	ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	defer cancel()
	db, err := openPostgresAudit(ctx, testConfig.databaseURL)
	if err != nil {
		b.Fatal(err)
	}
	defer db.close(context.Background())
	if _, err := db.findActiveUser(ctx, testConfig.username); err != nil {
		b.Fatal(err)
	}

	env := &testEnvironment{cfg: testConfig, client: newHTTPClient(), db: db, familyIDs: make(map[string]struct{}), rawSecrets: make(map[string]struct{}), rawRefreshTokens: make(map[string]struct{})}
	defer func() {
		if transport, ok := env.client.Transport.(*http.Transport); ok {
			transport.CloseIdleConnections()
		}
	}()

	initialContext, initialCancel := context.WithTimeout(context.Background(), 15*time.Second)
	_, currentPair, err := env.loginUntracked(initialContext, testConfig.username, testConfig.password)
	initialCancel()
	if err != nil {
		b.Fatal(err)
	}

	b.ReportAllocs()
	b.ResetTimer()
	for index := 0; index < b.N; index++ {
		requestContext, requestCancel := context.WithTimeout(context.Background(), 20*time.Second)
		result, nextPair, err := env.refreshUntracked(requestContext, currentPair.RefreshToken)
		requestCancel()
		if err != nil {
			b.Fatal(err)
		}
		if result.StatusCode != http.StatusOK {
			b.Fatalf("refresh benchmark returned HTTP %d: %s", result.StatusCode, string(result.Body))
		}
		currentPair = nextPair
	}
	b.StopTimer()

	cleanupContext, cleanupCancel := context.WithTimeout(context.Background(), 10*time.Second)
	defer cleanupCancel()
	if result, err := env.logout(cleanupContext, currentPair.RefreshToken); err != nil || result.StatusCode != http.StatusNoContent {
		b.Fatalf("benchmark session cleanup failed: result=%d err=%v", result.StatusCode, err)
	}
}
