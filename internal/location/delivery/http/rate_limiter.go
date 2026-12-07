package httpdelivery

import (
	"net"
	"net/http"
	"strconv"
	"strings"
	"sync"
	"time"
)

const (
	locationCodeResolveLimit  = 5
	locationCodeResolveWindow = time.Minute
)

type locationCodeRateLimiter struct {
	mu sync.Mutex

	limit  int
	window time.Duration

	now         func() time.Time
	lastCleanup time.Time
	attempts    map[string][]time.Time
}

func newLocationCodeRateLimiter(
	limit int,
	window time.Duration,
) *locationCodeRateLimiter {
	now := time.Now()

	return &locationCodeRateLimiter{
		limit:       limit,
		window:      window,
		now:         time.Now,
		lastCleanup: now,
		attempts:    make(map[string][]time.Time),
	}
}

func (l *locationCodeRateLimiter) middleware(
	next http.Handler,
) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		clientIP := clientIPFromRemoteAddr(r.RemoteAddr)

		allowed, retryAfter := l.allow(clientIP)
		if !allowed {
			seconds := int64(retryAfter / time.Second)

			if retryAfter%time.Second != 0 {
				seconds++
			}

			if seconds < 1 {
				seconds = 1
			}

			w.Header().Set("Retry-After", strconv.FormatInt(seconds, 10))

			writeLocationJSON(w, http.StatusTooManyRequests, apiErrorResponse{
				Error: apiErrorDetail{
					Code:    "TOO_MANY_ATTEMPTS",
					Message: "too many attempts",
				},
			})
			return
		}

		next.ServeHTTP(w, r)
	})
}

func (l *locationCodeRateLimiter) allow(
	clientIP string,
) (bool, time.Duration) {
	now := l.now()

	l.mu.Lock()
	defer l.mu.Unlock()

	cutoff := now.Add(-l.window)

	// Periodically remove expired client entries to bound memory usage.
	if now.Sub(l.lastCleanup) >= l.window {
		for ip, timestamps := range l.attempts {
			firstValid := 0

			for firstValid < len(timestamps) &&
				!timestamps[firstValid].After(cutoff) {
				firstValid++
			}

			if firstValid == len(timestamps) {
				delete(l.attempts, ip)
				continue
			}

			l.attempts[ip] = append(
				[]time.Time(nil),
				timestamps[firstValid:]...,
			)
		}

		l.lastCleanup = now
	}

	timestamps := l.attempts[clientIP]

	firstValid := 0
	for firstValid < len(timestamps) &&
		!timestamps[firstValid].After(cutoff) {
		firstValid++
	}

	timestamps = timestamps[firstValid:]

	if len(timestamps) >= l.limit {
		retryAfter := timestamps[0].Add(l.window).Sub(now)

		l.attempts[clientIP] = timestamps

		return false, retryAfter
	}

	l.attempts[clientIP] = append(timestamps, now)

	return true, 0
}

func clientIPFromRemoteAddr(remoteAddr string) string {
	host, _, err := net.SplitHostPort(remoteAddr)
	if err == nil {
		remoteAddr = host
	}

	remoteAddr = strings.Trim(remoteAddr, "[]")

	if ip := net.ParseIP(remoteAddr); ip != nil {
		return ip.String()
	}

	if remoteAddr == "" {
		return "unknown"
	}

	return remoteAddr
}
