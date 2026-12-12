package internaltest

import (
	"errors"
	"sync"
	"testing"
	"time"

	appauth "FB/internal/application/auth"
	"FB/internal/domain/identity"
	"FB/internal/platform/observability"
)

func TestBatch4LimiterCapacityFailsClosed(t *testing.T) {
	cfg := appauth.DefaultLoginRateLimitConfig()
	cfg.MaxEntries = 2

	clock := newBatch4FakeClock(time.Unix(1_800_000_000, 0))
	metrics := observability.NewAuthMetrics()

	limiter := newBatch4RateLimiter(
		t, cfg, clock, newBatch4TestLogger(), metrics,
	)

	reservation, decision, err := limiter.Begin(
		"192.0.2.101",
		"first-user",
	)
	if err != nil || !decision.Allowed || reservation == nil {
		t.Fatalf(
			"first reservation = (%v, %+v, %v)",
			reservation,
			decision,
			err,
		)
	}

	if _, err := reservation.Complete(
		appauth.LoginAttemptInternalFailure,
	); err != nil {
		t.Fatalf("Complete(internal) error = %v", err)
	}

	_, decision, err = limiter.Begin(
		"192.0.2.102",
		"second-user",
	)
	if !errors.Is(err, appauth.ErrLoginRateLimiterCapacity) {
		t.Fatalf(
			"capacity error = %v, want ErrLoginRateLimiterCapacity",
			err,
		)
	}
	if decision.Allowed || decision.Policy != appauth.RateLimitPolicyCapacity {
		t.Fatalf("capacity decision = %+v", decision)
	}

	snapshot := metrics.Snapshot()
	if snapshot.RateLimitUnavailable != 1 {
		t.Fatalf(
			"limiter unavailable count = %d, want 1",
			snapshot.RateLimitUnavailable,
		)
	}
}

func TestBatch4LimiterCleanupRemovesExpiredEntries(t *testing.T) {
	cfg := appauth.DefaultLoginRateLimitConfig()
	cfg.CleanupInterval = time.Second
	cfg.IPEscalationReset = 2 * time.Minute

	clock := newBatch4FakeClock(time.Unix(1_800_000_000, 0))
	metrics := observability.NewAuthMetrics()

	limiter := newBatch4RateLimiter(
		t, cfg, clock, newBatch4TestLogger(), metrics,
	)

	reservation, decision, err := limiter.Begin(
		"192.0.2.110",
		"old-user",
	)
	if err != nil || !decision.Allowed || reservation == nil {
		t.Fatalf("initial reservation failed: decision=%+v error=%v", decision, err)
	}

	if _, err := reservation.Complete(
		appauth.LoginAttemptInternalFailure,
	); err != nil {
		t.Fatalf("Complete(internal) error = %v", err)
	}

	clock.Advance(3 * time.Minute)

	next, decision, err := limiter.Begin(
		"192.0.2.111",
		"new-user",
	)
	if err != nil || !decision.Allowed || next == nil {
		t.Fatalf("new reservation failed: decision=%+v error=%v", decision, err)
	}

	snapshot := metrics.Snapshot()

	if snapshot.RateLimiterCleanedEntries < 2 {
		t.Fatalf(
			"cleaned entries = %d, want at least 2",
			snapshot.RateLimiterCleanedEntries,
		)
	}
	if snapshot.RateLimiterEntries != 2 {
		t.Fatalf(
			"active limiter entries = %d, want 2",
			snapshot.RateLimiterEntries,
		)
	}

	if _, err := next.Complete(
		appauth.LoginAttemptInternalFailure,
	); err != nil {
		t.Fatalf("Complete(internal) error = %v", err)
	}
}

func TestBatch4ReservationCannotCompleteTwice(t *testing.T) {
	cfg := appauth.DefaultLoginRateLimitConfig()
	clock := newBatch4FakeClock(time.Unix(1_800_000_000, 0))

	limiter := newBatch4RateLimiter(
		t, cfg, clock, newBatch4TestLogger(), nil,
	)

	reservation, decision, err := limiter.Begin(
		"192.0.2.120",
		"reservation-user",
	)
	if err != nil || !decision.Allowed || reservation == nil {
		t.Fatalf("Begin() failed: decision=%+v error=%v", decision, err)
	}

	if _, err := reservation.Complete(
		appauth.LoginAttemptInternalFailure,
	); err != nil {
		t.Fatalf("first Complete() error = %v", err)
	}

	if _, err := reservation.Complete(
		appauth.LoginAttemptInvalid,
	); !errors.Is(err, appauth.ErrLoginAttemptCompleted) {
		t.Fatalf(
			"second Complete() error = %v, want ErrLoginAttemptCompleted",
			err,
		)
	}
}

func TestBatch4HTTPSessionFailureDoesNotCountAsBadPassword(t *testing.T) {
	cfg := appauth.DefaultLoginRateLimitConfig()
	clock := newBatch4FakeClock(time.Unix(1_800_000_000, 0))
	metrics := observability.NewAuthMetrics()

	limiter := newBatch4RateLimiter(
		t, cfg, clock, newBatch4TestLogger(), metrics,
	)

	login := newBatch4FakeLogin(
		identity.User{
			ID:       "batch-4-user",
			Username: "endruw",
			Status:   identity.AccountStatusActive,
		},
		nil,
	)

	sessions := &batch4FakeSessionManager{
		startErr: errors.New("session database failure"),
	}

	engine := newBatch4HTTPRouter(
		t,
		login,
		sessions,
		limiter,
		metrics,
	)

	for i := 0; i < 6; i++ {
		response := batch4PerformLoginRequest(
			t,
			engine,
			"192.0.2.130:1234",
			"ENDRUW",
		)

		if response.Code != 503 {
			t.Fatalf("request %d status = %d, want 503", i+1, response.Code)
		}
	}

	snapshot := metrics.Snapshot()

	if snapshot.RateLimitFailures != 0 {
		t.Fatalf(
			"rate limit failures = %d, want 0",
			snapshot.RateLimitFailures,
		)
	}
	if snapshot.IPLockdowns != 0 {
		t.Fatalf("IP lockdowns = %d, want 0", snapshot.IPLockdowns)
	}
	if login.Calls() != 6 {
		t.Fatalf("login calls = %d, want 6", login.Calls())
	}
}

func TestBatch4RateLimiterMetricsConcurrentRecording(t *testing.T) {
	metrics := observability.NewAuthMetrics()

	const workers = 16
	const recordsPerWorker = 100

	var wg sync.WaitGroup
	wg.Add(workers)

	for i := 0; i < workers; i++ {
		go func() {
			defer wg.Done()

			for j := 0; j < recordsPerWorker; j++ {
				metrics.RecordRateLimitDecision(
					appauth.RateLimitPolicyPair,
					appauth.RateLimitDecisionAllowed,
					time.Millisecond,
				)

				metrics.RecordRateLimitFailure()
				metrics.RecordLoginHTTPRequest(200, 2*time.Millisecond)
			}
		}()
	}

	wg.Wait()

	got := metrics.Snapshot()
	want := uint64(workers * recordsPerWorker)

	if got.RateLimitAllowed != want {
		t.Fatalf(
			"allowed metrics = %d, want %d",
			got.RateLimitAllowed,
			want,
		)
	}
	if got.RateLimitFailures != want {
		t.Fatalf(
			"failure metrics = %d, want %d",
			got.RateLimitFailures,
			want,
		)
	}
	if got.HTTPLoginSuccess != want {
		t.Fatalf(
			"HTTP success metrics = %d, want %d",
			got.HTTPLoginSuccess,
			want,
		)
	}
}
