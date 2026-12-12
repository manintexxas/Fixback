package observability

import (
	"sync/atomic"
	"time"
)

var latencyBounds = [...]uint64{
	1_000_000,
	5_000_000,
	10_000_000,
	25_000_000,
	50_000_000,
	100_000_000,
	250_000_000,
	500_000_000,
	1_000_000_000,
}

type durationHistogram struct {
	count   atomic.Uint64
	sumNS   atomic.Uint64
	buckets [10]atomic.Uint64
}

type DurationSnapshot struct {
	Count   uint64
	SumNS   uint64
	Buckets [10]uint64
}

type AuthMetrics struct {
	attempts         atomic.Uint64
	succeeded        atomic.Uint64
	rejected         atomic.Uint64
	internalErrors   atomic.Uint64
	invalidUsername  atomic.Uint64
	userNotFound     atomic.Uint64
	passwordMismatch atomic.Uint64
	inactiveAccount  atomic.Uint64

	totalDuration      durationHistogram
	validationDuration durationHistogram
	repositoryDuration durationHistogram
	passwordDuration   durationHistogram
}

type AuthSnapshot struct {
	Attempts         uint64
	Succeeded        uint64
	Rejected         uint64
	InternalErrors   uint64
	InvalidUsername  uint64
	UserNotFound     uint64
	PasswordMismatch uint64
	InactiveAccount  uint64

	TotalDuration      DurationSnapshot
	ValidationDuration DurationSnapshot
	RepositoryDuration DurationSnapshot
	PasswordDuration   DurationSnapshot
}

func NewAuthMetrics() *AuthMetrics {
	return &AuthMetrics{}
}

func (m *AuthMetrics) RecordLogin(
	outcome string,
	reason string,
	total time.Duration,
	validation time.Duration,
	repository time.Duration,
	password time.Duration,
) {
	if m == nil {
		return
	}

	m.attempts.Add(1)

	switch outcome {
	case "success":
		m.succeeded.Add(1)
	case "rejected":
		m.rejected.Add(1)
	default:
		m.internalErrors.Add(1)
	}

	switch reason {
	case "USERNAME_INVALID":
		m.invalidUsername.Add(1)
	case "USER_NOT_FOUND":
		m.userNotFound.Add(1)
	case "PASSWORD_MISMATCH":
		m.passwordMismatch.Add(1)
	case "ACCOUNT_NOT_ACTIVE":
		m.inactiveAccount.Add(1)
	}

	m.totalDuration.observe(total)
	m.validationDuration.observe(validation)
	m.repositoryDuration.observe(repository)
	m.passwordDuration.observe(password)
}

func (m *AuthMetrics) Snapshot() AuthSnapshot {
	if m == nil {
		return AuthSnapshot{}
	}

	return AuthSnapshot{
		Attempts:         m.attempts.Load(),
		Succeeded:        m.succeeded.Load(),
		Rejected:         m.rejected.Load(),
		InternalErrors:   m.internalErrors.Load(),
		InvalidUsername:  m.invalidUsername.Load(),
		UserNotFound:     m.userNotFound.Load(),
		PasswordMismatch: m.passwordMismatch.Load(),
		InactiveAccount:  m.inactiveAccount.Load(),

		TotalDuration:      m.totalDuration.snapshot(),
		ValidationDuration: m.validationDuration.snapshot(),
		RepositoryDuration: m.repositoryDuration.snapshot(),
		PasswordDuration:   m.passwordDuration.snapshot(),
	}
}

func (h *durationHistogram) observe(duration time.Duration) {
	if duration < 0 {
		return
	}

	value := uint64(duration.Nanoseconds())

	h.count.Add(1)
	h.sumNS.Add(value)

	for i, bound := range latencyBounds {
		if value <= bound {
			for j := i; j < len(latencyBounds); j++ {
				h.buckets[j].Add(1)
			}
			break
		}
	}

	// The final bucket represents +Inf.
	h.buckets[len(h.buckets)-1].Add(1)
}

func (h *durationHistogram) snapshot() DurationSnapshot {
	var result DurationSnapshot

	result.Count = h.count.Load()
	result.SumNS = h.sumNS.Load()

	for i := range h.buckets {
		result.Buckets[i] = h.buckets[i].Load()
	}

	return result
}
