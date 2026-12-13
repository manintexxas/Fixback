package login_flow

import (
	"context"
	"net/http"
	"sort"
	"sync"
	"sync/atomic"
	"testing"
	"time"
)

type stressSummary struct {
	completed   int64
	rateLimited int64
	failed      int64
	latencies   []time.Duration
	mu          sync.Mutex
}

func runStressScenario(t *testing.T, env *testEnvironment) {
	requests := env.cfg.stressRequests
	concurrency := env.cfg.stressConcurrency
	if requests <= 0 {
		t.Skip("stress mode is disabled")
	}

	ctx, cancel := context.WithTimeout(context.Background(), 10*time.Minute)
	defer cancel()

	started := time.Now()
	var next atomic.Int64
	var waitGroup sync.WaitGroup
	summary := &stressSummary{latencies: make([]time.Duration, 0, requests)}
	for worker := 0; worker < concurrency; worker++ {
		waitGroup.Add(1)
		go func() {
			defer waitGroup.Done()
			for {
				index := int(next.Add(1) - 1)
				if index >= requests || ctx.Err() != nil {
					return
				}

				requestStarted := time.Now()
				result, pair, err := env.loginUntracked(ctx, env.cfg.username, env.cfg.password)
				latency := time.Since(requestStarted)
				summary.mu.Lock()
				summary.latencies = append(summary.latencies, latency)
				summary.mu.Unlock()

				if err != nil {
					atomic.AddInt64(&summary.failed, 1)
					continue
				}
				switch result.StatusCode {
				case http.StatusOK:
					logoutResult, logoutErr := env.logout(ctx, pair.RefreshToken)
					if logoutErr != nil || logoutResult.StatusCode != http.StatusNoContent {
						atomic.AddInt64(&summary.failed, 1)
						continue
					}
					atomic.AddInt64(&summary.completed, 1)
				case http.StatusTooManyRequests:
					atomic.AddInt64(&summary.rateLimited, 1)
				default:
					atomic.AddInt64(&summary.failed, 1)
				}
			}
		}()
	}
	waitGroup.Wait()

	elapsed := time.Since(started)
	summary.mu.Lock()
	latencies := append([]time.Duration(nil), summary.latencies...)
	summary.mu.Unlock()
	sort.Slice(latencies, func(i, j int) bool { return latencies[i] < latencies[j] })

	completed := atomic.LoadInt64(&summary.completed)
	rateLimited := atomic.LoadInt64(&summary.rateLimited)
	failed := atomic.LoadInt64(&summary.failed)
	throughput := float64(completed) / elapsed.Seconds()
	t.Logf("stress: requested=%d concurrency=%d completed=%d rate_limited=%d failed=%d elapsed=%s throughput=%.2f successful_flows/sec p50=%s p95=%s p99=%s",
		requests, concurrency, completed, rateLimited, failed, elapsed, throughput,
		percentile(latencies, 50), percentile(latencies, 95), percentile(latencies, 99))

	if failed != 0 {
		t.Fatalf("stress scenario observed %d unexpected failures", failed)
	}
	if completed+rateLimited < int64(requests) {
		t.Fatalf("stress scenario stopped early: accounted=%d requested=%d", completed+rateLimited, requests)
	}
}

func percentile(values []time.Duration, percentile int) time.Duration {
	if len(values) == 0 {
		return 0
	}
	index := (percentile*len(values) + 99) / 100
	if index < 1 {
		index = 1
	}
	if index > len(values) {
		index = len(values)
	}
	return values[index-1]
}
