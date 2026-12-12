package auth

import (
	"crypto/hmac"
	"crypto/rand"
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"fmt"
	"log/slog"
	"net"
	"net/netip"
	"sync"
	"sync/atomic"
	"time"

	"FB/internal/domain/identity"
)

var (
	ErrLoginRateLimiterCapacity = errors.New("login rate limiter capacity reached")
	ErrLoginAttemptCompleted    = errors.New("login attempt already completed")
	ErrInvalidLoginAttempt      = errors.New("invalid login attempt outcome")
	ErrInvalidClientIP          = errors.New("invalid client IP address")
)

const (
	RateLimitPolicyNone     = "none"
	RateLimitPolicyPair     = "ip_username"
	RateLimitPolicyIP       = "ip_aggregate"
	RateLimitPolicyCapacity = "capacity"

	RateLimitDecisionAllowed     = "allowed"
	RateLimitDecisionBlocked     = "blocked"
	RateLimitDecisionUnavailable = "unavailable"

	MaxIPLockdownLevel = 7
)

type LoginRateLimitConfig struct {
	PairLimit    int
	PairWindow   time.Duration
	PairCooldown time.Duration

	IPLimit        int
	IPWindow       time.Duration
	IPBaseCooldown time.Duration
	IPMaxCooldown  time.Duration

	IPEscalationReset time.Duration

	CleanupInterval time.Duration
	MaxEntries      int
}

func DefaultLoginRateLimitConfig() LoginRateLimitConfig {
	return LoginRateLimitConfig{
		PairLimit:    5,
		PairWindow:   60 * time.Second,
		PairCooldown: 30 * time.Second,

		IPLimit:        20,
		IPWindow:       60 * time.Second,
		IPBaseCooldown: 30 * time.Second,
		IPMaxCooldown:  30 * time.Minute,

		IPEscalationReset: 24 * time.Hour,

		CleanupInterval: time.Minute,
		MaxEntries:      100_000,
	}
}

func (c LoginRateLimitConfig) Validate() error {
	if c.PairLimit <= 0 {
		return errors.New("pair limit must be greater than zero")
	}
	if c.PairWindow <= 0 {
		return errors.New("pair window must be greater than zero")
	}
	if c.PairCooldown <= 0 {
		return errors.New("pair cooldown must be greater than zero")
	}

	if c.IPLimit <= 0 {
		return errors.New("IP limit must be greater than zero")
	}
	if c.IPWindow <= 0 {
		return errors.New("IP window must be greater than zero")
	}
	if c.IPBaseCooldown <= 0 {
		return errors.New("IP base cooldown must be greater than zero")
	}
	if c.IPMaxCooldown < c.IPBaseCooldown {
		return errors.New("IP maximum cooldown cannot be below base cooldown")
	}
	if c.IPEscalationReset <= 0 {
		return errors.New("IP escalation reset must be greater than zero")
	}
	if c.CleanupInterval <= 0 {
		return errors.New("cleanup interval must be greater than zero")
	}
	if c.MaxEntries < 2 {
		return errors.New("maximum entries must be at least two")
	}

	return nil
}

type LoginRateLimitDecision struct {
	Allowed       bool
	Policy        string
	RetryAfter    time.Duration
	LockdownLevel int
}

type LoginAttemptOutcome string

const (
	LoginAttemptSuccess         LoginAttemptOutcome = "success"
	LoginAttemptInvalid         LoginAttemptOutcome = "invalid_credentials"
	LoginAttemptInternalFailure LoginAttemptOutcome = "internal_error"
)

type LoginAttemptHandle interface {
	Complete(outcome LoginAttemptOutcome) (LoginRateLimitDecision, error)
}

type LoginRateLimiter interface {
	Begin(
		clientIP string,
		username string,
	) (LoginAttemptHandle, LoginRateLimitDecision, error)
}

// LoginRateLimitObserver must use bounded metric dimensions.
// Raw IP addresses and usernames must never become metric labels.
type LoginRateLimitObserver interface {
	RecordRateLimitDecision(
		policy string,
		decision string,
		duration time.Duration,
	)

	RecordRateLimitFailure()

	RecordPairLockdown(cooldown time.Duration)

	RecordIPLockdown(level int, cooldown time.Duration)

	RecordRateLimiterState(
		entries int,
		activeIPLockdowns int,
		highestLockdownLevel int,
	)

	RecordRateLimiterCleanup(removed int)
}

type pairBucket struct {
	failures     []time.Time
	inFlight     int
	blockedUntil time.Time
	generation   uint64
	lastSeen     time.Time
}

type ipBucket struct {
	failures     []time.Time
	inFlight     int
	blockedUntil time.Time
	generation   uint64

	lockdownLevel  int
	lastLockdownAt time.Time
	lastSeen       time.Time
}

type InMemoryLoginRateLimiter struct {
	mu sync.Mutex

	config   LoginRateLimitConfig
	now      func() time.Time
	logger   *slog.Logger
	observer LoginRateLimitObserver

	fingerprintKey [32]byte

	pairs map[string]*pairBucket
	ips   map[string]*ipBucket

	lastCleanup time.Time
}

type loginAttemptReservation struct {
	limiter *InMemoryLoginRateLimiter

	pairKey string
	ipKey   string

	pairGeneration uint64
	ipGeneration   uint64

	ipFingerprint string

	completed atomic.Bool
}

type limiterStateSnapshot struct {
	entries              int
	activeIPLockdowns    int
	highestLockdownLevel int
}

func NewInMemoryLoginRateLimiter(
	config LoginRateLimitConfig,
	logger *slog.Logger,
	observer LoginRateLimitObserver,
) (*InMemoryLoginRateLimiter, error) {
	return NewInMemoryLoginRateLimiterWithClock(
		config,
		logger,
		observer,
		time.Now,
	)
}

// NewInMemoryLoginRateLimiterWithClock allows deterministic time-based tests.
// Production composition should use NewInMemoryLoginRateLimiter.
func NewInMemoryLoginRateLimiterWithClock(
	config LoginRateLimitConfig,
	logger *slog.Logger,
	observer LoginRateLimitObserver,
	now func() time.Time,
) (*InMemoryLoginRateLimiter, error) {
	if err := config.Validate(); err != nil {
		return nil, fmt.Errorf("invalid login rate limit config: %w", err)
	}
	if now == nil {
		return nil, errors.New("rate limiter clock is required")
	}
	if logger == nil {
		logger = slog.Default()
	}

	limiter := &InMemoryLoginRateLimiter{
		config:   config,
		now:      now,
		logger:   logger,
		observer: observer,
		pairs:    make(map[string]*pairBucket),
		ips:      make(map[string]*ipBucket),
	}

	if _, err := rand.Read(limiter.fingerprintKey[:]); err != nil {
		return nil, fmt.Errorf("generate rate limiter fingerprint key: %w", err)
	}

	limiter.lastCleanup = now()

	return limiter, nil
}

// ClientIPFromRemoteAddr extracts an IP address from net/http RemoteAddr.
// Forwarding headers are intentionally not trusted here.
func ClientIPFromRemoteAddr(remoteAddr string) (string, error) {
	host, _, err := net.SplitHostPort(remoteAddr)
	if err != nil {
		host = remoteAddr
	}

	address, err := netip.ParseAddr(host)
	if err != nil {
		return "", ErrInvalidClientIP
	}

	return address.Unmap().String(), nil
}

func (l *InMemoryLoginRateLimiter) Begin(
	clientIP string,
	username string,
) (LoginAttemptHandle, LoginRateLimitDecision, error) {
	started := time.Now()
	now := l.now()

	normalizedIP, err := normalizeClientIP(clientIP)
	if err != nil {
		return nil, LoginRateLimitDecision{
			Allowed: false,
			Policy:  RateLimitPolicyCapacity,
		}, err
	}

	canonicalUsername := identity.NormalizeUsername(username)

	ipKey := l.fingerprint("ip", normalizedIP)
	pairKey := l.fingerprint("pair", normalizedIP, canonicalUsername)
	ipFingerprint := ipKey[:12]

	l.mu.Lock()

	removed := l.cleanupIfDueLocked(now)

	pair := l.pairs[pairKey]
	ip := l.ips[ipKey]

	neededEntries := 0
	if pair == nil {
		neededEntries++
	}
	if ip == nil {
		neededEntries++
	}

	currentEntries := len(l.pairs) + len(l.ips)

	if currentEntries+neededEntries > l.config.MaxEntries {
		snapshot := l.stateSnapshotLocked(now)
		l.mu.Unlock()

		l.recordCleanup(removed, snapshot)
		l.recordDecision(
			RateLimitPolicyCapacity,
			RateLimitDecisionUnavailable,
			time.Since(started),
		)

		l.logger.Error(
			"auth.rate_limiter.capacity_reached",
			"component", "rate_limiter",
			"active_entries", snapshot.entries,
		)

		return nil, LoginRateLimitDecision{
			Allowed: false,
			Policy:  RateLimitPolicyCapacity,
		}, ErrLoginRateLimiterCapacity
	}

	if pair == nil {
		pair = &pairBucket{}
		l.pairs[pairKey] = pair
	}

	if ip == nil {
		ip = &ipBucket{}
		l.ips[ipKey] = ip
	}

	pair.lastSeen = now
	ip.lastSeen = now

	l.prunePairLocked(pair, now)
	l.pruneIPLocked(ip, now)

	decision := l.currentBlockDecision(pair, ip, now)

	if decision.Allowed {
		pairSaturated := len(pair.failures)+pair.inFlight >= l.config.PairLimit
		ipSaturated := len(ip.failures)+ip.inFlight >= l.config.IPLimit

		if pairSaturated {
			decision = LoginRateLimitDecision{
				Allowed: false,
				Policy:  RateLimitPolicyPair,
				RetryAfter: retryAfterForSaturation(
					pair.failures,
					l.config.PairWindow,
					now,
				),
			}
		}

		if ipSaturated {
			ipDecision := LoginRateLimitDecision{
				Allowed: false,
				Policy:  RateLimitPolicyIP,
				RetryAfter: retryAfterForSaturation(
					ip.failures,
					l.config.IPWindow,
					now,
				),
				LockdownLevel: ip.lockdownLevel,
			}

			decision = moreRestrictiveDecision(decision, ipDecision)
		}
	}

	if decision.Allowed {
		pair.inFlight++
		ip.inFlight++

		reservation := &loginAttemptReservation{
			limiter:        l,
			pairKey:        pairKey,
			ipKey:          ipKey,
			pairGeneration: pair.generation,
			ipGeneration:   ip.generation,
			ipFingerprint:  ipFingerprint,
		}

		snapshot := l.stateSnapshotLocked(now)
		l.mu.Unlock()

		l.recordCleanup(removed, snapshot)
		l.recordDecision(
			RateLimitPolicyNone,
			RateLimitDecisionAllowed,
			time.Since(started),
		)
		l.recordState(snapshot)

		return reservation, decision, nil
	}

	snapshot := l.stateSnapshotLocked(now)
	l.mu.Unlock()

	l.recordCleanup(removed, snapshot)
	l.recordDecision(
		decision.Policy,
		RateLimitDecisionBlocked,
		time.Since(started),
	)
	l.recordState(snapshot)

	return nil, decision, nil
}

func (a *loginAttemptReservation) Complete(
	outcome LoginAttemptOutcome,
) (LoginRateLimitDecision, error) {
	if a == nil || a.limiter == nil {
		return LoginRateLimitDecision{}, ErrInvalidLoginAttempt
	}

	switch outcome {
	case LoginAttemptSuccess,
		LoginAttemptInvalid,
		LoginAttemptInternalFailure:
	default:
		return LoginRateLimitDecision{}, ErrInvalidLoginAttempt
	}

	if !a.completed.CompareAndSwap(false, true) {
		return LoginRateLimitDecision{}, ErrLoginAttemptCompleted
	}

	l := a.limiter
	now := l.now()

	var (
		pairTriggered bool
		ipTriggered   bool
		ipLevel       int
		ipCooldown    time.Duration
	)

	l.mu.Lock()

	pair := l.pairs[a.pairKey]
	ip := l.ips[a.ipKey]

	if pair == nil || ip == nil {
		l.mu.Unlock()
		return LoginRateLimitDecision{}, errors.New("rate limiter reservation state missing")
	}

	if pair.inFlight > 0 {
		pair.inFlight--
	}
	if ip.inFlight > 0 {
		ip.inFlight--
	}

	pair.lastSeen = now
	ip.lastSeen = now

	switch outcome {
	case LoginAttemptSuccess:
		// Successful authentication resets only the IP + username bucket.
		// Aggregate IP history and progressive lockdown history remain intact.
		if pair.generation == a.pairGeneration {
			pair.failures = nil
			pair.generation++
		}

	case LoginAttemptInvalid:
		if pair.generation == a.pairGeneration {
			l.prunePairLocked(pair, now)
			pair.failures = append(pair.failures, now)

			if len(pair.failures) >= l.config.PairLimit &&
				!pair.blockedUntil.After(now) {
				pair.blockedUntil = now.Add(l.config.PairCooldown)
				pair.failures = nil
				pair.generation++
				pairTriggered = true
			}
		}

		if ip.generation == a.ipGeneration {
			l.pruneIPLocked(ip, now)
			ip.failures = append(ip.failures, now)

			if len(ip.failures) >= l.config.IPLimit &&
				!ip.blockedUntil.After(now) {
				ipLevel, ipCooldown = l.nextIPLockdownLocked(ip, now)

				ip.blockedUntil = now.Add(ipCooldown)
				ip.failures = nil
				ip.generation++
				ipTriggered = true
			}
		}

	case LoginAttemptInternalFailure:
		// Release reservations without counting a failure.
	}

	decision := l.currentBlockDecision(pair, ip, now)
	snapshot := l.stateSnapshotLocked(now)

	l.mu.Unlock()

	if outcome == LoginAttemptInvalid && l.observer != nil {
		l.observer.RecordRateLimitFailure()
	}

	if pairTriggered {
		if l.observer != nil {
			l.observer.RecordPairLockdown(l.config.PairCooldown)
		}

		l.logger.Warn(
			"auth.rate_limiter.pair_lockdown",
			"component", "rate_limiter",
			"policy", RateLimitPolicyPair,
			"ip_fingerprint", a.ipFingerprint,
			"cooldown_seconds", int64(l.config.PairCooldown.Seconds()),
		)
	}

	if ipTriggered {
		if l.observer != nil {
			l.observer.RecordIPLockdown(ipLevel, ipCooldown)
		}

		l.logger.Warn(
			"auth.rate_limiter.ip_lockdown",
			"component", "rate_limiter",
			"policy", RateLimitPolicyIP,
			"ip_fingerprint", a.ipFingerprint,
			"lockdown_level", ipLevel,
			"cooldown_seconds", int64(ipCooldown.Seconds()),
		)
	}

	l.recordState(snapshot)

	return decision, nil
}

func (l *InMemoryLoginRateLimiter) nextIPLockdownLocked(
	ip *ipBucket,
	now time.Time,
) (int, time.Duration) {
	if ip.lastLockdownAt.IsZero() ||
		now.Sub(ip.lastLockdownAt) >= l.config.IPEscalationReset {
		ip.lockdownLevel = 0
	}

	if ip.lockdownLevel < MaxIPLockdownLevel {
		ip.lockdownLevel++
	}

	level := ip.lockdownLevel
	ip.lastLockdownAt = now

	cooldown := l.config.IPBaseCooldown

	for i := 1; i < level; i++ {
		if cooldown >= l.config.IPMaxCooldown/2 {
			cooldown = l.config.IPMaxCooldown
			break
		}
		cooldown *= 2
	}

	if cooldown > l.config.IPMaxCooldown {
		cooldown = l.config.IPMaxCooldown
	}

	return level, cooldown
}

func (l *InMemoryLoginRateLimiter) currentBlockDecision(
	pair *pairBucket,
	ip *ipBucket,
	now time.Time,
) LoginRateLimitDecision {
	decision := LoginRateLimitDecision{
		Allowed: true,
		Policy:  RateLimitPolicyNone,
	}

	if pair != nil && pair.blockedUntil.After(now) {
		decision = LoginRateLimitDecision{
			Allowed:    false,
			Policy:     RateLimitPolicyPair,
			RetryAfter: pair.blockedUntil.Sub(now),
		}
	}

	if ip != nil && ip.blockedUntil.After(now) {
		ipDecision := LoginRateLimitDecision{
			Allowed:       false,
			Policy:        RateLimitPolicyIP,
			RetryAfter:    ip.blockedUntil.Sub(now),
			LockdownLevel: ip.lockdownLevel,
		}
		decision = moreRestrictiveDecision(decision, ipDecision)
	}

	return decision
}

func moreRestrictiveDecision(
	current LoginRateLimitDecision,
	candidate LoginRateLimitDecision,
) LoginRateLimitDecision {
	if candidate.Allowed {
		return current
	}
	if current.Allowed || candidate.RetryAfter > current.RetryAfter {
		return candidate
	}
	return current
}

func retryAfterForSaturation(
	failures []time.Time,
	window time.Duration,
	now time.Time,
) time.Duration {
	if len(failures) == 0 {
		// Existing reservations are still being processed. Ask the client
		// to retry shortly; this does not create a new lockdown.
		return time.Second
	}

	retryAfter := failures[0].Add(window).Sub(now)
	if retryAfter <= 0 {
		return time.Second
	}

	return retryAfter
}

func (l *InMemoryLoginRateLimiter) prunePairLocked(
	pair *pairBucket,
	now time.Time,
) {
	pair.failures = pruneFailures(
		pair.failures,
		now.Add(-l.config.PairWindow),
	)

	if !pair.blockedUntil.After(now) {
		pair.blockedUntil = time.Time{}
	}
}

func (l *InMemoryLoginRateLimiter) pruneIPLocked(
	ip *ipBucket,
	now time.Time,
) {
	ip.failures = pruneFailures(
		ip.failures,
		now.Add(-l.config.IPWindow),
	)

	if !ip.blockedUntil.After(now) {
		ip.blockedUntil = time.Time{}
	}
}

func pruneFailures(
	failures []time.Time,
	cutoff time.Time,
) []time.Time {
	firstValid := 0

	for firstValid < len(failures) &&
		!failures[firstValid].After(cutoff) {
		firstValid++
	}

	if firstValid == 0 {
		return failures
	}
	if firstValid == len(failures) {
		return nil
	}

	return append([]time.Time(nil), failures[firstValid:]...)
}

func (l *InMemoryLoginRateLimiter) cleanupIfDueLocked(now time.Time) int {
	if now.Sub(l.lastCleanup) < l.config.CleanupInterval {
		return 0
	}

	removed := 0

	for key, pair := range l.pairs {
		l.prunePairLocked(pair, now)

		expired := pair.inFlight == 0 &&
			len(pair.failures) == 0 &&
			pair.blockedUntil.IsZero() &&
			now.Sub(pair.lastSeen) >= l.config.PairWindow

		if expired {
			delete(l.pairs, key)
			removed++
		}
	}

	for key, ip := range l.ips {
		l.pruneIPLocked(ip, now)

		if ip.lockdownLevel > 0 &&
			!ip.lastLockdownAt.IsZero() &&
			now.Sub(ip.lastLockdownAt) >= l.config.IPEscalationReset {
			ip.lockdownLevel = 0
			ip.lastLockdownAt = time.Time{}
		}

		expired := ip.inFlight == 0 &&
			len(ip.failures) == 0 &&
			ip.blockedUntil.IsZero() &&
			ip.lockdownLevel == 0 &&
			now.Sub(ip.lastSeen) >= l.config.IPEscalationReset

		if expired {
			delete(l.ips, key)
			removed++
		}
	}

	l.lastCleanup = now

	if removed > 0 {
		l.logger.Debug(
			"auth.rate_limiter.cleanup",
			"component", "rate_limiter",
			"removed_entries", removed,
			"active_entries", len(l.pairs)+len(l.ips),
		)
	}

	return removed
}

func (l *InMemoryLoginRateLimiter) stateSnapshotLocked(
	now time.Time,
) limiterStateSnapshot {
	snapshot := limiterStateSnapshot{
		entries: len(l.pairs) + len(l.ips),
	}

	for _, ip := range l.ips {
		if ip.blockedUntil.After(now) {
			snapshot.activeIPLockdowns++
		}
		if ip.lockdownLevel > snapshot.highestLockdownLevel {
			snapshot.highestLockdownLevel = ip.lockdownLevel
		}
	}

	return snapshot
}

func (l *InMemoryLoginRateLimiter) recordState(
	snapshot limiterStateSnapshot,
) {
	if l.observer == nil {
		return
	}

	l.observer.RecordRateLimiterState(
		snapshot.entries,
		snapshot.activeIPLockdowns,
		snapshot.highestLockdownLevel,
	)
}

func (l *InMemoryLoginRateLimiter) recordCleanup(
	removed int,
	snapshot limiterStateSnapshot,
) {
	if l.observer == nil {
		return
	}

	if removed > 0 {
		l.observer.RecordRateLimiterCleanup(removed)
	}

	l.recordState(snapshot)
}

func (l *InMemoryLoginRateLimiter) recordDecision(
	policy string,
	decision string,
	duration time.Duration,
) {
	if l.observer == nil {
		return
	}

	l.observer.RecordRateLimitDecision(policy, decision, duration)
}

func (l *InMemoryLoginRateLimiter) fingerprint(
	namespace string,
	values ...string,
) string {
	mac := hmac.New(sha256.New, l.fingerprintKey[:])

	_, _ = mac.Write([]byte(namespace))
	_, _ = mac.Write([]byte{0})

	for _, value := range values {
		_, _ = mac.Write([]byte(value))
		_, _ = mac.Write([]byte{0})
	}

	return hex.EncodeToString(mac.Sum(nil))
}

func normalizeClientIP(value string) (string, error) {
	address, err := netip.ParseAddr(value)
	if err != nil {
		return "", ErrInvalidClientIP
	}

	return address.Unmap().String(), nil
}
