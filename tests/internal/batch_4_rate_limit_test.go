package internaltest

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync"
	"testing"
	"time"

	appauth "FB/internal/application/auth"
	"FB/internal/domain/identity"
	"FB/internal/platform/config"
	"FB/internal/platform/observability"
)

func batch4Attempt(
	t testing.TB,
	limiter appauth.LoginRateLimiter,
	ip string,
	username string,
	outcome appauth.LoginAttemptOutcome,
) appauth.LoginRateLimitDecision {
	t.Helper()

	reservation, decision, err := limiter.Begin(ip, username)
	if err != nil {
		t.Fatalf("Begin() error = %v", err)
	}
	if !decision.Allowed || reservation == nil {
		t.Fatalf("Begin() decision = %+v, want allowed reservation", decision)
	}

	result, err := reservation.Complete(outcome)
	if err != nil {
		t.Fatalf("Complete() error = %v", err)
	}

	return result
}

func batch4Fail(
	t testing.TB,
	limiter appauth.LoginRateLimiter,
	ip string,
	username string,
) appauth.LoginRateLimitDecision {
	t.Helper()

	return batch4Attempt(
		t,
		limiter,
		ip,
		username,
		appauth.LoginAttemptInvalid,
	)
}

func batch4ReachIPThreshold(
	t testing.TB,
	limiter appauth.LoginRateLimiter,
	ip string,
	usernamePrefix string,
) appauth.LoginRateLimitDecision {
	t.Helper()

	var result appauth.LoginRateLimitDecision

	for i := 0; i < 20; i++ {
		result = batch4Fail(
			t,
			limiter,
			ip,
			fmt.Sprintf("%s-%d", usernamePrefix, i),
		)

		if i < 19 && !result.Allowed {
			t.Fatalf(
				"attempt %d unexpectedly triggered lockdown: %+v",
				i+1,
				result,
			)
		}
	}

	if result.Allowed ||
		result.Policy != appauth.RateLimitPolicyIP {
		t.Fatalf("20th IP failure decision = %+v", result)
	}

	return result
}

func TestBatch4LoginUsesCanonicalUsername(t *testing.T) {
	h := newBatch2TestHarness(t)

	passwordInput := "Password-ABC123"

	_, err := h.service.Authenticate(
		context.Background(),
		"ENDRUW",
		passwordInput,
	)
	if err != nil {
		t.Fatalf("Authenticate() error = %v", err)
	}

	_, validatorInputs := h.usernames.snapshot()
	if len(validatorInputs) != 1 || validatorInputs[0] != "endruw" {
		t.Fatalf("validator inputs = %#v, want [endruw]", validatorInputs)
	}

	_, repositoryInputs := h.users.snapshot()
	if len(repositoryInputs) != 1 || repositoryInputs[0] != "endruw" {
		t.Fatalf("repository inputs = %#v, want [endruw]", repositoryInputs)
	}

	_, verifyCalls := h.passwords.snapshot()
	if len(verifyCalls) != 1 || verifyCalls[0].plain != passwordInput {
		t.Fatalf("password verification calls = %+v; password must remain unchanged", verifyCalls)
	}

	metrics := h.metrics.snapshot()
	if len(metrics) != 1 {
		t.Fatalf("login metric calls = %d, want 1", len(metrics))
	}
}

func TestBatch4NormalizeUsernameASCIIOnly(t *testing.T) {
	tests := []struct {
		input string
		want  string
	}{
		{"Endruw", "endruw"},
		{"ENDRUW", "endruw"},
		{"eNdRuW", "endruw"},
		{"Fixback_2026", "fixback_2026"},
		{" Endruw ", " endruw "},
		{"İENDRUW", "İendruw"},
	}

	for _, tc := range tests {
		t.Run(tc.input, func(t *testing.T) {
			got := identity.NormalizeUsername(tc.input)
			if got != tc.want {
				t.Fatalf(
					"NormalizeUsername(%q) = %q, want %q",
					tc.input,
					got,
					tc.want,
				)
			}
		})
	}
}

func TestBatch4PairLimitUsesCanonicalUsername(t *testing.T) {
	cfg := appauth.DefaultLoginRateLimitConfig()
	clock := newBatch4FakeClock(time.Unix(1_800_000_000, 0))
	limiter := newBatch4RateLimiter(
		t, cfg, clock, newBatch4TestLogger(), nil,
	)

	inputs := []string{
		"Endruw",
		"endruw",
		"ENDRUW",
		"eNdRuW",
		"ENDRUW",
	}

	var final appauth.LoginRateLimitDecision

	for i, username := range inputs {
		final = batch4Fail(t, limiter, "192.0.2.10", username)

		if i < 4 && !final.Allowed {
			t.Fatalf("attempt %d unexpectedly blocked: %+v", i+1, final)
		}
	}

	if final.Allowed ||
		final.Policy != appauth.RateLimitPolicyPair {
		t.Fatalf("fifth pair failure decision = %+v", final)
	}
	if final.RetryAfter != 30*time.Second {
		t.Fatalf("RetryAfter = %v, want 30s", final.RetryAfter)
	}

	reservation, decision, err := limiter.Begin(
		"192.0.2.10",
		"another-user",
	)
	if err != nil {
		t.Fatalf("Begin(other username) error = %v", err)
	}
	if !decision.Allowed || reservation == nil {
		t.Fatalf("different username was blocked: %+v", decision)
	}

	if _, err := reservation.Complete(
		appauth.LoginAttemptInternalFailure,
	); err != nil {
		t.Fatalf("Complete(internal) error = %v", err)
	}
}

func TestBatch4PairCooldownExpires(t *testing.T) {
	cfg := appauth.DefaultLoginRateLimitConfig()
	clock := newBatch4FakeClock(time.Unix(1_800_000_000, 0))
	limiter := newBatch4RateLimiter(
		t, cfg, clock, newBatch4TestLogger(), nil,
	)

	for i := 0; i < cfg.PairLimit; i++ {
		batch4Fail(t, limiter, "192.0.2.11", "Endruw")
	}

	clock.Advance(cfg.PairCooldown)

	reservation, decision, err := limiter.Begin(
		"192.0.2.11",
		"ENDRUW",
	)
	if err != nil {
		t.Fatalf("Begin() after cooldown error = %v", err)
	}
	if !decision.Allowed || reservation == nil {
		t.Fatalf("pair remained blocked: %+v", decision)
	}

	result, err := reservation.Complete(appauth.LoginAttemptInvalid)
	if err != nil {
		t.Fatalf("Complete() error = %v", err)
	}
	if !result.Allowed {
		t.Fatalf("post-cooldown failure unexpectedly blocked: %+v", result)
	}
}

func TestBatch4IPProgressiveLockdown(t *testing.T) {
	cfg := appauth.DefaultLoginRateLimitConfig()
	clock := newBatch4FakeClock(time.Unix(1_800_000_000, 0))
	limiter := newBatch4RateLimiter(
		t, cfg, clock, newBatch4TestLogger(), nil,
	)

	expected := []time.Duration{
		30 * time.Second,
		time.Minute,
		2 * time.Minute,
		4 * time.Minute,
		8 * time.Minute,
		16 * time.Minute,
		30 * time.Minute,
	}

	for index, cooldown := range expected {
		level := index + 1

		decision := batch4ReachIPThreshold(
			t,
			limiter,
			"198.51.100.20",
			fmt.Sprintf("level-%d", level),
		)

		if decision.LockdownLevel != level {
			t.Fatalf(
				"lockdown level = %d, want %d",
				decision.LockdownLevel,
				level,
			)
		}
		if decision.RetryAfter != cooldown {
			t.Fatalf(
				"level %d cooldown = %v, want %v",
				level,
				decision.RetryAfter,
				cooldown,
			)
		}

		clock.Advance(cooldown)

		reservation, next, err := limiter.Begin(
			"198.51.100.20",
			fmt.Sprintf("post-lockdown-%d", level),
		)
		if err != nil {
			t.Fatalf("Begin() after level %d: %v", level, err)
		}
		if !next.Allowed || reservation == nil {
			t.Fatalf(
				"IP remained blocked after level %d: %+v",
				level,
				next,
			)
		}

		if _, err := reservation.Complete(
			appauth.LoginAttemptInternalFailure,
		); err != nil {
			t.Fatalf("Complete(internal) error = %v", err)
		}
	}
}

func TestBatch4IPLockdownResetsAfterTwentyFourHours(t *testing.T) {
	cfg := appauth.DefaultLoginRateLimitConfig()
	clock := newBatch4FakeClock(time.Unix(1_800_000_000, 0))
	limiter := newBatch4RateLimiter(
		t, cfg, clock, newBatch4TestLogger(), nil,
	)

	first := batch4ReachIPThreshold(
		t, limiter, "198.51.100.21", "first-period",
	)
	if first.LockdownLevel != 1 {
		t.Fatalf("first lockdown level = %d, want 1", first.LockdownLevel)
	}

	clock.Advance(cfg.IPEscalationReset + time.Second)

	second := batch4ReachIPThreshold(
		t, limiter, "198.51.100.21", "second-period",
	)
	if second.LockdownLevel != 1 {
		t.Fatalf("level after reset = %d, want 1", second.LockdownLevel)
	}
	if second.RetryAfter != cfg.IPBaseCooldown {
		t.Fatalf(
			"cooldown after reset = %v, want %v",
			second.RetryAfter,
			cfg.IPBaseCooldown,
		)
	}
}

func TestBatch4InternalErrorsDoNotCountAsFailures(t *testing.T) {
	cfg := appauth.DefaultLoginRateLimitConfig()
	clock := newBatch4FakeClock(time.Unix(1_800_000_000, 0))
	metrics := observability.NewAuthMetrics()

	limiter := newBatch4RateLimiter(
		t, cfg, clock, newBatch4TestLogger(), metrics,
	)

	for i := 0; i < 25; i++ {
		decision := batch4Attempt(
			t,
			limiter,
			"192.0.2.30",
			"Endruw",
			appauth.LoginAttemptInternalFailure,
		)
		if !decision.Allowed {
			t.Fatalf("internal error attempt was blocked: %+v", decision)
		}
	}

	snapshot := metrics.Snapshot()
	if snapshot.RateLimitFailures != 0 || snapshot.IPLockdowns != 0 {
		t.Fatalf("internal errors affected limiter metrics: %+v", snapshot)
	}
}

func TestBatch4SuccessResetsOnlyPairBucket(t *testing.T) {
	cfg := appauth.DefaultLoginRateLimitConfig()
	clock := newBatch4FakeClock(time.Unix(1_800_000_000, 0))
	limiter := newBatch4RateLimiter(
		t, cfg, clock, newBatch4TestLogger(), nil,
	)

	for i := 0; i < 4; i++ {
		if decision := batch4Fail(t, limiter, "192.0.2.40", "Endruw"); !decision.Allowed {
			t.Fatalf("failure %d unexpectedly blocked: %+v", i+1, decision)
		}
	}

	batch4Attempt(
		t,
		limiter,
		"192.0.2.40",
		"ENDRUW",
		appauth.LoginAttemptSuccess,
	)

	for i := 0; i < 4; i++ {
		decision := batch4Fail(t, limiter, "192.0.2.40", "endruw")
		if !decision.Allowed {
			t.Fatalf("pair was not reset after success: %+v", decision)
		}
	}

	final := batch4Fail(t, limiter, "192.0.2.40", "eNdRuW")
	if final.Allowed || final.Policy != appauth.RateLimitPolicyPair {
		t.Fatalf("fifth post-reset failure decision = %+v", final)
	}
}

func TestBatch4SuccessDoesNotResetAggregateIPFailures(t *testing.T) {
	cfg := appauth.DefaultLoginRateLimitConfig()
	cfg.PairLimit = 10
	cfg.IPLimit = 5

	clock := newBatch4FakeClock(time.Unix(1_800_000_000, 0))
	limiter := newBatch4RateLimiter(
		t, cfg, clock, newBatch4TestLogger(), nil,
	)

	for i := 0; i < 4; i++ {
		decision := batch4Fail(
			t,
			limiter,
			"192.0.2.50",
			fmt.Sprintf("user-%d", i),
		)
		if !decision.Allowed {
			t.Fatalf("IP blocked before fifth failure: %+v", decision)
		}
	}

	batch4Attempt(
		t,
		limiter,
		"192.0.2.50",
		"successful-user",
		appauth.LoginAttemptSuccess,
	)

	final := batch4Fail(t, limiter, "192.0.2.50", "fifth-user")
	if final.Allowed || final.Policy != appauth.RateLimitPolicyIP {
		t.Fatalf("aggregate IP history reset unexpectedly: %+v", final)
	}
}

func TestBatch4ConcurrentReservationsRespectPairLimit(t *testing.T) {
	cfg := appauth.DefaultLoginRateLimitConfig()
	cfg.IPLimit = 1_000

	clock := newBatch4FakeClock(time.Unix(1_800_000_000, 0))
	limiter := newBatch4RateLimiter(
		t, cfg, clock, newBatch4TestLogger(), nil,
	)

	const workers = 64

	var (
		mu           sync.Mutex
		reservations []appauth.LoginAttemptHandle
		allowed      int
		blocked      int
		errorsCount  int
	)

	var wg sync.WaitGroup
	wg.Add(workers)

	for i := 0; i < workers; i++ {
		go func() {
			defer wg.Done()

			reservation, decision, err := limiter.Begin(
				"192.0.2.60",
				"Endruw",
			)

			mu.Lock()
			defer mu.Unlock()

			if err != nil {
				errorsCount++
				return
			}

			if decision.Allowed && reservation != nil {
				allowed++
				reservations = append(reservations, reservation)
				return
			}

			blocked++
		}()
	}

	wg.Wait()

	if errorsCount != 0 {
		t.Fatalf("Begin() errors = %d, want 0", errorsCount)
	}
	if allowed != cfg.PairLimit {
		t.Fatalf(
			"allowed reservations = %d, want %d",
			allowed,
			cfg.PairLimit,
		)
	}
	if blocked != workers-cfg.PairLimit {
		t.Fatalf(
			"blocked reservations = %d, want %d",
			blocked,
			workers-cfg.PairLimit,
		)
	}

	for _, reservation := range reservations {
		if _, err := reservation.Complete(
			appauth.LoginAttemptInternalFailure,
		); err != nil {
			t.Fatalf("Complete(internal) error = %v", err)
		}
	}
}

func TestBatch4ClientIPFromRemoteAddr(t *testing.T) {
	tests := []struct {
		name       string
		remoteAddr string
		want       string
		wantErr    bool
	}{
		{
			name:       "IPv4",
			remoteAddr: "192.0.2.10:5000",
			want:       "192.0.2.10",
		},
		{
			name:       "IPv6",
			remoteAddr: "[2001:db8::1]:5000",
			want:       "2001:db8::1",
		},
		{
			name:       "invalid address",
			remoteAddr: "not-an-ip:5000",
			wantErr:    true,
		},
	}

	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			got, err := appauth.ClientIPFromRemoteAddr(tc.remoteAddr)

			if tc.wantErr {
				if !errors.Is(err, appauth.ErrInvalidClientIP) {
					t.Fatalf("error = %v, want ErrInvalidClientIP", err)
				}
				return
			}

			if err != nil {
				t.Fatalf("ClientIPFromRemoteAddr() error = %v", err)
			}
			if got != tc.want {
				t.Fatalf("IP = %q, want %q", got, tc.want)
			}
		})
	}
}

func TestBatch4LimiterLogDoesNotContainRawIdentifiers(t *testing.T) {
	cfg := appauth.DefaultLoginRateLimitConfig()
	clock := newBatch4FakeClock(time.Unix(1_800_000_000, 0))

	var logBuffer bytes.Buffer
	logger := slog.New(
		slog.NewTextHandler(
			&logBuffer,
			&slog.HandlerOptions{Level: slog.LevelDebug},
		),
	)

	limiter := newBatch4RateLimiter(t, cfg, clock, logger, nil)

	for i := 0; i < cfg.PairLimit; i++ {
		batch4Fail(
			t,
			limiter,
			"192.0.2.77",
			"PrivateUsernameValue",
		)
	}

	output := logBuffer.String()

	for _, secret := range []string{
		"192.0.2.77",
		"PrivateUsernameValue",
	} {
		if strings.Contains(output, secret) {
			t.Errorf("limiter log leaked %q: %s", secret, output)
		}
	}

	if !strings.Contains(output, "auth.rate_limiter.pair_lockdown") {
		t.Fatalf("pair lockdown event missing: %s", output)
	}
}

func TestBatch4HTTPPairLimitReturns429AndRetryAfter(t *testing.T) {
	cfg := appauth.DefaultLoginRateLimitConfig()
	clock := newBatch4FakeClock(time.Unix(1_800_000_000, 0))
	metrics := observability.NewAuthMetrics()

	limiter := newBatch4RateLimiter(
		t, cfg, clock, newBatch4TestLogger(), metrics,
	)

	login := newBatch4FakeLogin(
		identity.User{},
		appauth.ErrInvalidCredentials,
	)
	sessions := &batch4FakeSessionManager{}

	engine := newBatch4HTTPRouter(t, login, sessions, limiter, metrics)

	for i := 0; i < 5; i++ {
		response := batch4PerformLoginRequest(
			t,
			engine,
			"192.0.2.80:1234",
			"Endruw",
		)

		wantStatus := http.StatusUnauthorized
		if i == 4 {
			wantStatus = http.StatusTooManyRequests
		}

		if response.Code != wantStatus {
			t.Fatalf(
				"attempt %d status = %d, want %d; body=%s",
				i+1,
				response.Code,
				wantStatus,
				response.Body.String(),
			)
		}

		if i == 4 && response.Header().Get("Retry-After") != "30" {
			t.Fatalf(
				"Retry-After = %q, want 30",
				response.Header().Get("Retry-After"),
			)
		}
	}

	response := batch4PerformLoginRequest(
		t,
		engine,
		"192.0.2.80:1234",
		"ENDRUW",
	)
	if response.Code != http.StatusTooManyRequests {
		t.Fatalf("blocked status = %d, want 429", response.Code)
	}
	if login.Calls() != 5 {
		t.Fatalf("LoginService calls = %d, want 5", login.Calls())
	}

	snapshot := metrics.Snapshot()
	if snapshot.HTTPLoginUnauthorized != 4 ||
		snapshot.HTTPLoginRateLimited != 2 {
		t.Fatalf("unexpected HTTP login metrics: %+v", snapshot)
	}
}

func TestBatch4HTTPIPLockdownIgnoresForwardedHeader(t *testing.T) {
	cfg := appauth.DefaultLoginRateLimitConfig()
	clock := newBatch4FakeClock(time.Unix(1_800_000_000, 0))
	metrics := observability.NewAuthMetrics()

	limiter := newBatch4RateLimiter(
		t, cfg, clock, newBatch4TestLogger(), metrics,
	)

	login := newBatch4FakeLogin(
		identity.User{},
		appauth.ErrInvalidCredentials,
	)
	sessions := &batch4FakeSessionManager{}

	engine := newBatch4HTTPRouter(t, login, sessions, limiter, metrics)

	for i := 0; i < cfg.IPLimit; i++ {
		response := batch4PerformLoginRequest(
			t,
			engine,
			"198.51.100.90:1234",
			fmt.Sprintf("user-%d", i),
		)

		wantStatus := http.StatusUnauthorized
		if i == cfg.IPLimit-1 {
			wantStatus = http.StatusTooManyRequests
		}

		if response.Code != wantStatus {
			t.Fatalf(
				"attempt %d status = %d, want %d",
				i+1,
				response.Code,
				wantStatus,
			)
		}
	}

	response := batch4PerformLoginRequestWithForwardedIP(
		t,
		engine,
		"198.51.100.90:1234",
		"203.0.113.10",
		"another-user",
	)

	if response.Code != http.StatusTooManyRequests {
		t.Fatalf("forwarded IP bypass status = %d, want 429", response.Code)
	}
	if login.Calls() != cfg.IPLimit {
		t.Fatalf(
			"LoginService calls = %d, want %d",
			login.Calls(),
			cfg.IPLimit,
		)
	}

	clock.Advance(cfg.IPBaseCooldown)

	response = batch4PerformLoginRequest(
		t,
		engine,
		"198.51.100.90:1234",
		"new-window-user",
	)

	if response.Code != http.StatusUnauthorized {
		t.Fatalf("post-cooldown status = %d, want 401", response.Code)
	}
}

func TestBatch4HTTPInternalFailureDoesNotLockIP(t *testing.T) {
	cfg := appauth.DefaultLoginRateLimitConfig()
	clock := newBatch4FakeClock(time.Unix(1_800_000_000, 0))
	metrics := observability.NewAuthMetrics()

	limiter := newBatch4RateLimiter(
		t, cfg, clock, newBatch4TestLogger(), metrics,
	)

	login := newBatch4FakeLogin(
		identity.User{},
		appauth.ErrLoginUnavailable,
	)
	sessions := &batch4FakeSessionManager{}

	engine := newBatch4HTTPRouter(t, login, sessions, limiter, metrics)

	for i := 0; i < 25; i++ {
		response := batch4PerformLoginRequest(
			t,
			engine,
			"192.0.2.100:1234",
			fmt.Sprintf("user-%d", i),
		)

		if response.Code != http.StatusServiceUnavailable {
			t.Fatalf(
				"attempt %d status = %d, want 503",
				i+1,
				response.Code,
			)
		}
	}

	snapshot := metrics.Snapshot()
	if snapshot.RateLimitFailures != 0 || snapshot.IPLockdowns != 0 {
		t.Fatalf("internal errors affected limiter metrics: %+v", snapshot)
	}
}

func TestBatch4LoginRateLimitConfigDefaults(t *testing.T) {
	got := config.DefaultLoginRateLimitConfig()
	if err := got.Validate(); err != nil {
		t.Fatalf("default config validation error = %v", err)
	}

	if got.PairLimit != 5 ||
		got.PairWindow != time.Minute ||
		got.PairCooldown != 30*time.Second {
		t.Fatalf("unexpected pair config: %+v", got)
	}

	if got.IPLimit != 20 ||
		got.IPWindow != time.Minute ||
		got.IPBaseCooldown != 30*time.Second ||
		got.IPMaxCooldown != 30*time.Minute {
		t.Fatalf("unexpected IP config: %+v", got)
	}
}

func TestBatch4LoginRateLimitConfigEnvironmentOverride(t *testing.T) {
	t.Setenv("AUTH_LOGIN_PAIR_LIMIT", "7")
	t.Setenv("AUTH_LOGIN_PAIR_WINDOW", "90s")
	t.Setenv("AUTH_LOGIN_IP_LIMIT", "25")
	t.Setenv("AUTH_LOGIN_IP_MAX_COOLDOWN", "45m")
	t.Setenv("AUTH_LOGIN_RATE_LIMIT_MAX_ENTRIES", "5000")

	got, err := config.LoadLoginRateLimitConfig()
	if err != nil {
		t.Fatalf("LoadLoginRateLimitConfig() error = %v", err)
	}

	if got.PairLimit != 7 ||
		got.PairWindow != 90*time.Second ||
		got.IPLimit != 25 ||
		got.IPMaxCooldown != 45*time.Minute ||
		got.MaxEntries != 5_000 {
		t.Fatalf("environment overrides not applied: %+v", got)
	}
}

func TestBatch4LoginRateLimitConfigRejectsInvalidValues(t *testing.T) {
	t.Setenv("AUTH_LOGIN_PAIR_LIMIT", "0")

	if _, err := config.LoadLoginRateLimitConfig(); err == nil {
		t.Fatal("invalid pair limit returned no error")
	}
}

func TestBatch4ObservabilityRecordsRateLimiterAndNormalization(t *testing.T) {
	metrics := observability.NewAuthMetrics()

	metrics.RecordUsernameNormalization(time.Millisecond)
	metrics.RecordRateLimitDecision(
		appauth.RateLimitPolicyPair,
		appauth.RateLimitDecisionAllowed,
		2*time.Millisecond,
	)
	metrics.RecordRateLimitFailure()
	metrics.RecordPairLockdown(30 * time.Second)
	metrics.RecordIPLockdown(2, time.Minute)
	metrics.RecordRateLimiterState(10, 1, 2)
	metrics.RecordRateLimiterCleanup(3)
	metrics.RecordLoginHTTPRequest(http.StatusTooManyRequests, 5*time.Millisecond)

	got := metrics.Snapshot()

	if got.UsernameNormalizationDuration.Count != 1 {
		t.Fatalf(
			"normalization observations = %d, want 1",
			got.UsernameNormalizationDuration.Count,
		)
	}
	if got.RateLimitAllowed != 1 ||
		got.RateLimitFailures != 1 ||
		got.PairLockdowns != 1 ||
		got.IPLockdowns != 1 {
		t.Fatalf("rate limiter counters = %+v", got)
	}
	if got.RateLimiterEntries != 10 ||
		got.ActiveIPLockdowns != 1 ||
		got.HighestIPLockdownLevel != 2 {
		t.Fatalf("rate limiter state metrics = %+v", got)
	}
	if got.RateLimiterCleanedEntries != 3 {
		t.Fatalf(
			"cleaned entries = %d, want 3",
			got.RateLimiterCleanedEntries,
		)
	}
	if got.HTTPLoginRateLimited != 1 ||
		got.HTTPLoginDuration.Count != 1 {
		t.Fatalf("HTTP login metrics = %+v", got)
	}
}

func batch4PerformLoginRequest(
	t testing.TB,
	engine http.Handler,
	remoteAddr string,
	username string,
) *httptest.ResponseRecorder {
	t.Helper()

	return batch4PerformLoginRequestWithForwardedIP(
		t,
		engine,
		remoteAddr,
		"",
		username,
	)
}

func batch4PerformLoginRequestWithForwardedIP(
	t testing.TB,
	engine http.Handler,
	remoteAddr string,
	forwardedIP string,
	username string,
) *httptest.ResponseRecorder {
	t.Helper()

	body, err := json.Marshal(map[string]string{
		"username": username,
		"password": "incorrect-password",
	})
	if err != nil {
		t.Fatalf("marshal login request: %v", err)
	}

	request := httptest.NewRequest(
		http.MethodPost,
		"/v1/auth/login",
		bytes.NewReader(body),
	)
	request.RemoteAddr = remoteAddr

	if forwardedIP != "" {
		request.Header.Set("X-Forwarded-For", forwardedIP)
	}

	request.Header.Set("Content-Type", "application/json")

	response := httptest.NewRecorder()
	engine.ServeHTTP(response, request)

	return response
}
