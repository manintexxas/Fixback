package observability

import (
	"net/http"
	"sync/atomic"
	"time"
)

// AuthRequestMetrics decorates the existing authentication collector with
// request lifecycle counters. It deliberately does not add user- or IP-based
// dimensions.
type AuthRequestMetrics struct {
	base *AuthMetrics

	timedOut      atomic.Uint64
	cancelled     atomic.Uint64
	loginTimedOut atomic.Uint64
}

type AuthRequestSnapshot struct {
	AuthRequestsTimedOut  uint64
	AuthRequestsCancelled uint64
	LoginRequestsTimedOut uint64

	Login AuthSnapshot
}

func NewAuthRequestMetrics(base *AuthMetrics) *AuthRequestMetrics {
	return &AuthRequestMetrics{
		base: base,
	}
}

func (m *AuthRequestMetrics) RecordLoginHTTPRequest(
	statusCode int,
	duration time.Duration,
) {
	if m == nil {
		return
	}

	if statusCode == http.StatusGatewayTimeout {
		m.loginTimedOut.Add(1)
	}

	// 499 is an internal-only marker for client cancellation, not an HTTP
	// response status. Preserve duration data without counting it as an
	// ordinary or unknown HTTP response.
	if statusCode == 499 {
		if m.base != nil {
			m.base.httpLoginDuration.observe(duration)
		}
		return
	}

	if m.base == nil {
		return
	}

	m.base.RecordLoginHTTPRequest(statusCode, duration)
}

func (m *AuthRequestMetrics) RecordAuthRequestTimeout() {
	if m == nil {
		return
	}

	m.timedOut.Add(1)
}

func (m *AuthRequestMetrics) RecordAuthRequestCanceled() {
	if m == nil {
		return
	}

	m.cancelled.Add(1)
}

func (m *AuthRequestMetrics) Snapshot() AuthRequestSnapshot {
	if m == nil {
		return AuthRequestSnapshot{}
	}

	loginSnapshot := AuthSnapshot{}

	if m.base != nil {
		loginSnapshot = m.base.Snapshot()
	}

	return AuthRequestSnapshot{
		AuthRequestsTimedOut:  m.timedOut.Load(),
		AuthRequestsCancelled: m.cancelled.Load(),
		LoginRequestsTimedOut: m.loginTimedOut.Load(),
		Login:                 loginSnapshot,
	}
}
