package middleware

import (
	"net/http"
	"net/url"
	"strings"
)

// DevelopmentCORS applies the local development origin policy.
// This middleware must only be used in development environments.
func DevelopmentCORS(next http.Handler) http.Handler {
	if next == nil {
		next = http.NotFoundHandler()
	}

	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		origin := r.Header.Get("Origin")

		if origin != "" {
			if !isAllowedDevelopmentOrigin(origin) {
				http.Error(
					w,
					"origin is not allowed",
					http.StatusForbidden,
				)
				return
			}

			w.Header().Set("Access-Control-Allow-Origin", origin)
			w.Header().Add("Vary", "Origin")

			w.Header().Set(
				"Access-Control-Allow-Methods",
				"GET, POST, PATCH, OPTIONS",
			)

			w.Header().Set(
				"Access-Control-Allow-Headers",
				"Accept, Authorization, Content-Type",
			)

			w.Header().Set(
				"Access-Control-Expose-Headers",
				"Retry-After",
			)

			w.Header().Set("Access-Control-Max-Age", "600")
		}

		if r.Method == http.MethodOptions &&
			r.Header.Get("Access-Control-Request-Method") != "" {
			if origin == "" {
				http.Error(
					w,
					"origin is required",
					http.StatusForbidden,
				)
				return
			}

			w.WriteHeader(http.StatusNoContent)
			return
		}

		next.ServeHTTP(w, r)
	})
}

func isAllowedDevelopmentOrigin(origin string) bool {
	parsed, err := url.Parse(origin)
	if err != nil {
		return false
	}

	if parsed.Scheme != "http" ||
		parsed.Host == "" ||
		parsed.User != nil ||
		parsed.Path != "" ||
		parsed.RawQuery != "" ||
		parsed.Fragment != "" {
		return false
	}

	host := strings.ToLower(parsed.Hostname())

	switch host {
	case "localhost", "127.0.0.1", "::1":
		return true
	default:
		return false
	}
}
