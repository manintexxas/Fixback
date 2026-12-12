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

var cooldownBounds = [...]uint64{
	1_000_000_000,
	5_000_000_000,
	15_000_000_000,
	30_000_000_000,
	60_000_000_000,
	300_000_000_000,
	600_000_000_000,
	900_000_000_000,
	1_800_000_000_000,
}

type durationHistogram struct {
	count   atomic.Uint64
	sumNS   atomic.Uint64
	buckets [10]atomic.Uint64
}

type cooldownHistogram struct {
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

	totalDuration                 durationHistogram
	usernameNormalizationDuration durationHistogram
	validationDuration            durationHistogram
	repositoryDuration            durationHistogram
	passwordDuration              durationHistogram

	rateLimitAllowed     atomic.Uint64
	rateLimitBlocked     atomic.Uint64
	rateLimitUnavailable atomic.Uint64

	rateLimitPairBlocked atomic.Uint64
	rateLimitIPBlocked   atomic.Uint64
	rateLimitFailures    atomic.Uint64

	pairLockdowns atomic.Uint64
	ipLockdowns   atomic.Uint64

	rateLimiterCleanedEntries atomic.Uint64

	rateLimiterEntries     atomic.Int64
	activeIPLockdowns      atomic.Int64
	highestIPLockdownLevel atomic.Int64

	rateLimiterCheckDuration durationHistogram
	pairLockdownCooldown     cooldownHistogram
	ipLockdownCooldown       cooldownHistogram

	httpLoginSuccess       atomic.Uint64
	httpLoginBadRequest    atomic.Uint64
	httpLoginUnauthorized  atomic.Uint64
	httpLoginRateLimited   atomic.Uint64
	httpLoginUnavailable   atomic.Uint64
	httpLoginInternalError atomic.Uint64
	httpLoginOther         atomic.Uint64

	httpLoginDuration durationHistogram
}

// LoginMetricsAdapter adapts the LoginService metrics contract
// to the shared AuthMetrics collector.
type LoginMetricsAdapter struct {
	metrics *AuthMetrics
}

func NewLoginMetricsAdapter(metrics *AuthMetrics) *LoginMetricsAdapter {
	return &LoginMetricsAdapter{metrics: metrics}
}

func (a *LoginMetricsAdapter) RecordLogin(
	outcome string,
	reason string,
	total time.Duration,
	normalization time.Duration,
	validation time.Duration,
	repository time.Duration,
	password time.Duration,
) {
	if a == nil || a.metrics == nil {
		return
	}

	a.metrics.RecordLogin(
		outcome,
		reason,
		total,
		validation,
		repository,
		password,
	)

	a.metrics.RecordUsernameNormalization(normalization)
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

	TotalDuration                 DurationSnapshot
	UsernameNormalizationDuration DurationSnapshot
	ValidationDuration            DurationSnapshot
	RepositoryDuration            DurationSnapshot
	PasswordDuration              DurationSnapshot

	RateLimitAllowed     uint64
	RateLimitBlocked     uint64
	RateLimitUnavailable uint64

	RateLimitPairBlocked uint64
	RateLimitIPBlocked   uint64
	RateLimitFailures    uint64

	PairLockdowns uint64
	IPLockdowns   uint64

	RateLimiterCleanedEntries uint64

	RateLimiterEntries     int64
	ActiveIPLockdowns      int64
	HighestIPLockdownLevel int64

	RateLimiterCheckDuration DurationSnapshot
	PairLockdownCooldown     DurationSnapshot
	IPLockdownCooldown       DurationSnapshot

	HTTPLoginSuccess       uint64
	HTTPLoginBadRequest    uint64
	HTTPLoginUnauthorized  uint64
	HTTPLoginRateLimited   uint64
	HTTPLoginUnavailable   uint64
	HTTPLoginInternalError uint64
	HTTPLoginOther         uint64

	HTTPLoginDuration DurationSnapshot
}

func NewAuthMetrics() *AuthMetrics {
	return &AuthMetrics{}
}

// RecordLogin retains the existing Batch 2 collector signature.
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

func (m *AuthMetrics) RecordUsernameNormalization(duration time.Duration) {
	if m == nil {
		return
	}

	m.usernameNormalizationDuration.observe(duration)
}

func (m *AuthMetrics) RecordRateLimitDecision(
	policy string,
	decision string,
	duration time.Duration,
) {
	if m == nil {
		return
	}

	m.rateLimiterCheckDuration.observe(duration)

	switch decision {
	case "allowed":
		m.rateLimitAllowed.Add(1)

	case "blocked":
		m.rateLimitBlocked.Add(1)

		switch policy {
		case "ip_username":
			m.rateLimitPairBlocked.Add(1)
		case "ip_aggregate":
			m.rateLimitIPBlocked.Add(1)
		}

	case "unavailable":
		m.rateLimitUnavailable.Add(1)
	}
}

func (m *AuthMetrics) RecordRateLimitFailure() {
	if m == nil {
		return
	}

	m.rateLimitFailures.Add(1)
}

func (m *AuthMetrics) RecordPairLockdown(cooldown time.Duration) {
	if m == nil {
		return
	}

	m.pairLockdowns.Add(1)
	m.pairLockdownCooldown.observe(cooldown)
}

func (m *AuthMetrics) RecordIPLockdown(
	level int,
	cooldown time.Duration,
) {
	if m == nil {
		return
	}

	m.ipLockdowns.Add(1)
	m.ipLockdownCooldown.observe(cooldown)
	m.highestIPLockdownLevel.Store(int64(level))
}

func (m *AuthMetrics) RecordRateLimiterState(
	entries int,
	activeIPLockdowns int,
	highestLockdownLevel int,
) {
	if m == nil {
		return
	}

	m.rateLimiterEntries.Store(int64(entries))
	m.activeIPLockdowns.Store(int64(activeIPLockdowns))
	m.highestIPLockdownLevel.Store(int64(highestLockdownLevel))
}

func (m *AuthMetrics) RecordRateLimiterCleanup(removed int) {
	if m == nil || removed <= 0 {
		return
	}

	m.rateLimiterCleanedEntries.Add(uint64(removed))
}

func (m *AuthMetrics) RecordLoginHTTPRequest(
	statusCode int,
	duration time.Duration,
) {
	if m == nil {
		return
	}

	m.httpLoginDuration.observe(duration)

	switch statusCode {
	case 200:
		m.httpLoginSuccess.Add(1)
	case 400:
		m.httpLoginBadRequest.Add(1)
	case 401:
		m.httpLoginUnauthorized.Add(1)
	case 429:
		m.httpLoginRateLimited.Add(1)
	case 503:
		m.httpLoginUnavailable.Add(1)
	case 500:
		m.httpLoginInternalError.Add(1)
	default:
		m.httpLoginOther.Add(1)
	}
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

		TotalDuration:                 m.totalDuration.snapshot(),
		UsernameNormalizationDuration: m.usernameNormalizationDuration.snapshot(),
		ValidationDuration:            m.validationDuration.snapshot(),
		RepositoryDuration:            m.repositoryDuration.snapshot(),
		PasswordDuration:              m.passwordDuration.snapshot(),

		RateLimitAllowed:     m.rateLimitAllowed.Load(),
		RateLimitBlocked:     m.rateLimitBlocked.Load(),
		RateLimitUnavailable: m.rateLimitUnavailable.Load(),

		RateLimitPairBlocked: m.rateLimitPairBlocked.Load(),
		RateLimitIPBlocked:   m.rateLimitIPBlocked.Load(),
		RateLimitFailures:    m.rateLimitFailures.Load(),

		PairLockdowns: m.pairLockdowns.Load(),
		IPLockdowns:   m.ipLockdowns.Load(),

		RateLimiterCleanedEntries: m.rateLimiterCleanedEntries.Load(),

		RateLimiterEntries:     m.rateLimiterEntries.Load(),
		ActiveIPLockdowns:      m.activeIPLockdowns.Load(),
		HighestIPLockdownLevel: m.highestIPLockdownLevel.Load(),

		RateLimiterCheckDuration: m.rateLimiterCheckDuration.snapshot(),
		PairLockdownCooldown:     m.pairLockdownCooldown.snapshot(),
		IPLockdownCooldown:       m.ipLockdownCooldown.snapshot(),

		HTTPLoginSuccess:       m.httpLoginSuccess.Load(),
		HTTPLoginBadRequest:    m.httpLoginBadRequest.Load(),
		HTTPLoginUnauthorized:  m.httpLoginUnauthorized.Load(),
		HTTPLoginRateLimited:   m.httpLoginRateLimited.Load(),
		HTTPLoginUnavailable:   m.httpLoginUnavailable.Load(),
		HTTPLoginInternalError: m.httpLoginInternalError.Load(),
		HTTPLoginOther:         m.httpLoginOther.Load(),

		HTTPLoginDuration: m.httpLoginDuration.snapshot(),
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

	h.buckets[len(h.buckets)-1].Add(1)
}

func (h *cooldownHistogram) observe(duration time.Duration) {
	if duration < 0 {
		return
	}

	value := uint64(duration.Nanoseconds())

	h.count.Add(1)
	h.sumNS.Add(value)

	for i, bound := range cooldownBounds {
		if value <= bound {
			for j := i; j < len(cooldownBounds); j++ {
				h.buckets[j].Add(1)
			}
			break
		}
	}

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

func (h *cooldownHistogram) snapshot() DurationSnapshot {
	var result DurationSnapshot

	result.Count = h.count.Load()
	result.SumNS = h.sumNS.Load()

	for i := range h.buckets {
		result.Buckets[i] = h.buckets[i].Load()
	}

	return result
}
