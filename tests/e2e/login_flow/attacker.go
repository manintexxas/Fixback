package login_flow

import (
	"context"
	"encoding/base64"
	"encoding/json"
	"fmt"
	"net/http"
	"strconv"
	"strings"
	"testing"
	"time"
)

func runAttackerScenarios(t *testing.T, env *testEnvironment) {
	t.Run("malformed and ambiguous payloads are rejected", func(t *testing.T) {
		ctx, cancel := context.WithTimeout(context.Background(), 15*time.Second)
		defer cancel()

		cases := []struct {
			name string
			body []byte
		}{
			{name: "truncated JSON", body: []byte(`{"username":`)},
			{name: "unknown field", body: []byte(`{"username":"x","password":"y","is_admin":true}`)},
			{name: "multiple JSON values", body: []byte(`{"username":"x","password":"y"} {"username":"x"}`)},
			{name: "duplicate username key", body: []byte(`{"username":"first","username":"second","password":"x"}`)},
			{name: "case-variant duplicate username key", body: []byte(`{"username":"first","Username":"second","password":"x"}`)},
			{name: "oversized body", body: []byte(`{"username":"` + strings.Repeat("A", 20*1024) + `","password":"x"}`)},
		}
		for _, testCase := range cases {
			t.Run(testCase.name, func(t *testing.T) {
				result, err := env.requestBytes(ctx, http.MethodPost, loginPath, testCase.body, nil)
				if err != nil {
					t.Fatal(err)
				}
				if result.StatusCode != http.StatusBadRequest && result.StatusCode != http.StatusRequestEntityTooLarge {
					t.Fatalf("malformed request must be rejected with 400 or 413, got %d: %s", result.StatusCode, string(result.Body))
				}
			})
		}
	})

	t.Run("credential failure does not reveal account existence", func(t *testing.T) {
		ctx, cancel := context.WithTimeout(context.Background(), 20*time.Second)
		defer cancel()

		wrongPassword := env.cfg.password + "-incorrect-probe"
		env.recordSensitiveValue(wrongPassword)
		knownStarted := time.Now()
		known, _, err := env.login(ctx, env.cfg.username, wrongPassword)
		knownDuration := time.Since(knownStarted)
		if err != nil {
			t.Fatal(err)
		}
		if known.StatusCode != http.StatusUnauthorized {
			t.Fatalf("known username with wrong password should return 401, got %d", known.StatusCode)
		}

		suffix, err := randomSuffix()
		if err != nil {
			t.Fatal(err)
		}
		unknownStarted := time.Now()
		unknown, _, err := env.login(ctx, "nonexistent-"+suffix, wrongPassword)
		unknownDuration := time.Since(unknownStarted)
		if err != nil {
			t.Fatal(err)
		}
		if unknown.StatusCode != http.StatusUnauthorized {
			t.Fatalf("unknown username should return 401, got %d", unknown.StatusCode)
		}

		knownBody, err := canonicalJSON(known.Body)
		if err != nil {
			t.Fatalf("decode known-user error response: %v", err)
		}
		unknownBody, err := canonicalJSON(unknown.Body)
		if err != nil {
			t.Fatalf("decode unknown-user error response: %v", err)
		}
		if string(knownBody) != string(unknownBody) {
			t.Fatalf("public error responses disclose whether the username exists: known=%s unknown=%s", knownBody, unknownBody)
		}
		t.Logf("credential-failure timing sample (informational only): known_user=%s unknown_user=%s", knownDuration, unknownDuration)
		for _, secret := range []string{
			env.cfg.password,
			wrongPassword,
			env.cfg.username,
			"nonexistent-" + suffix,
		} {
			if secret == "" {
				continue
			}
			if strings.Contains(string(known.Body), secret) || strings.Contains(string(unknown.Body), secret) {
				t.Fatal("login error response leaked a submitted credential or account identifier")
			}
		}
	})

	t.Run("logout-all rejects missing authentication", func(t *testing.T) {
		ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
		defer cancel()
		result, err := env.requestJSON(ctx, http.MethodPost, logoutAllPath, map[string]string{}, nil)
		if err != nil {
			t.Fatal(err)
		}
		if result.StatusCode != http.StatusUnauthorized {
			t.Fatalf("logout-all without bearer authentication must return 401, got %d", result.StatusCode)
		}
	})

	t.Run("tampered access and refresh credentials are rejected", func(t *testing.T) {
		pair := mustLogin(t, env, env.cfg.username, env.cfg.password)
		ctx, cancel := context.WithTimeout(context.Background(), 15*time.Second)
		defer cancel()

		tamperedAccess := mutateJWTSignature(pair.AccessToken)
		accessResult, err := env.logoutAll(ctx, tamperedAccess)
		if err != nil {
			t.Fatal(err)
		}
		if accessResult.StatusCode != http.StatusUnauthorized {
			t.Fatalf("tampered access token must be rejected, got HTTP %d", accessResult.StatusCode)
		}

		unsupportedAlgorithm := unsupportedAlgorithmJWT()
		algorithmResult, err := env.logoutAll(ctx, unsupportedAlgorithm)
		if err != nil {
			t.Fatal(err)
		}
		if algorithmResult.StatusCode != http.StatusUnauthorized {
			t.Fatalf("JWT with unsupported algorithm must be rejected, got HTTP %d", algorithmResult.StatusCode)
		}

		tamperedRefresh := mutateOpaqueToken(pair.RefreshToken)
		refreshResult, _, err := env.refresh(ctx, tamperedRefresh)
		if err != nil {
			t.Fatal(err)
		}
		if refreshResult.StatusCode != http.StatusUnauthorized {
			t.Fatalf("tampered refresh token must be rejected, got HTTP %d", refreshResult.StatusCode)
		}
	})

	t.Run("empty and boundary credentials never authenticate", func(t *testing.T) {
		ctx, cancel := context.WithTimeout(context.Background(), 20*time.Second)
		defer cancel()
		cases := []map[string]string{
			{"username": "", "password": "x"},
			{"username": "   ", "password": "x"},
			{"username": "x", "password": ""},
			{"username": "x", "password": "   "},
			{"username": "x", "password": strings.Repeat("P", 1025)},
			{"username": strings.Repeat("U", 1025), "password": "x"},
			{"username": "\u0000", "password": "x"},
		}
		for index, payload := range cases {
			result, err := env.requestJSON(ctx, http.MethodPost, loginPath, payload, nil)
			if err != nil {
				t.Fatalf("boundary case %d: %v", index, err)
			}
			if result.StatusCode != http.StatusBadRequest && result.StatusCode != http.StatusUnauthorized && result.StatusCode != http.StatusTooManyRequests {
				t.Errorf("boundary case %d must not authenticate; expected 400, 401, or 429, got %d", index, result.StatusCode)
			}
		}
	})

	t.Run("account-IP pair lockout is scoped to the attempted pair", func(t *testing.T) {
		if env.cfg.rateLimitProbeMode != "pair" {
			t.Skip("set LOGIN_FLOW_RATE_LIMIT_PROBE_MODE=pair on an isolated API process")
		}

		ctx, cancel := context.WithTimeout(context.Background(), 45*time.Second)
		defer cancel()
		suffix, err := randomSuffix()
		if err != nil {
			t.Fatal(err)
		}
		pairUsername := "pair-probe-" + suffix
		pairProbePassword := "invalid-pair-probe-password"
		env.recordSensitiveValue(pairProbePassword)
		var limited *httpResult
		for attempt := 0; attempt < 100; attempt++ {
			result, err := env.requestJSON(ctx, http.MethodPost, loginPath, map[string]string{
				"username": pairUsername,
				"password": pairProbePassword,
			}, nil)
			if err != nil {
				t.Fatal(err)
			}
			if result.StatusCode == http.StatusTooManyRequests {
				limited = &result
				break
			}
			if result.StatusCode != http.StatusUnauthorized {
				t.Fatalf("unexpected status during pair-limit probe: %d", result.StatusCode)
			}
		}
		if limited == nil {
			t.Fatal("account-IP pair rate limit was not reached")
		}
		assertRetryAfter(t, *limited)

		repeated, err := env.requestJSON(ctx, http.MethodPost, loginPath, map[string]string{
			"username": pairUsername,
			"password": pairProbePassword,
		}, nil)
		if err != nil {
			t.Fatal(err)
		}
		if repeated.StatusCode != http.StatusTooManyRequests {
			t.Fatalf("limited account-IP pair was not kept under cooldown: HTTP %d", repeated.StatusCode)
		}
		assertRetryAfter(t, repeated)

		otherSuffix, err := randomSuffix()
		if err != nil {
			t.Fatal(err)
		}
		otherPair, err := env.requestJSON(ctx, http.MethodPost, loginPath, map[string]string{
			"username": "different-pair-" + otherSuffix,
			"password": pairProbePassword,
		}, nil)
		if err != nil {
			t.Fatal(err)
		}
		if otherPair.StatusCode != http.StatusUnauthorized {
			t.Fatalf("a locked pair must not automatically lock a fresh pair from the same client IP; got HTTP %d", otherPair.StatusCode)
		}
	})

	t.Run("forwarded IP spoofing cannot bypass the IP limit", func(t *testing.T) {
		if env.cfg.rateLimitProbeMode != "ip" {
			t.Skip("set LOGIN_FLOW_RATE_LIMIT_PROBE_MODE=ip on an isolated API process")
		}

		ctx, cancel := context.WithTimeout(context.Background(), 45*time.Second)
		defer cancel()

		ipProbePassword := "invalid-ip-probe-password"
		env.recordSensitiveValue(ipProbePassword)
		var limited *httpResult
		for attempt := 0; attempt < 200; attempt++ {
			suffix, err := randomSuffix()
			if err != nil {
				t.Fatal(err)
			}
			spoofedIP := fmt.Sprintf("198.51.100.%d", (attempt%200)+1)
			result, err := env.requestJSON(ctx, http.MethodPost, loginPath, map[string]string{
				"username": "attacker-" + suffix,
				"password": ipProbePassword,
			}, map[string]string{"X-Forwarded-For": spoofedIP})
			if err != nil {
				t.Fatal(err)
			}
			if result.StatusCode == http.StatusTooManyRequests {
				limited = &result
				break
			}
			if result.StatusCode != http.StatusUnauthorized {
				t.Fatalf("unexpected status during IP-limit probe: %d %s", result.StatusCode, string(result.Body))
			}
		}

		if limited == nil {
			t.Fatal("IP rate limit was not reached despite varied spoofed X-Forwarded-For values")
		}
		assertRetryAfter(t, *limited)

		newSuffix, err := randomSuffix()
		if err != nil {
			t.Fatal(err)
		}
		stillLimited, err := env.requestJSON(ctx, http.MethodPost, loginPath, map[string]string{
			"username": "after-lockout-" + newSuffix,
			"password": ipProbePassword,
		}, map[string]string{"X-Forwarded-For": "203.0.113.77"})
		if err != nil {
			t.Fatal(err)
		}
		if stillLimited.StatusCode != http.StatusTooManyRequests {
			t.Fatalf("changing X-Forwarded-For bypassed the active client-IP limit: HTTP %d", stillLimited.StatusCode)
		}
		assertRetryAfter(t, stillLimited)
	})
}

func unsupportedAlgorithmJWT() string {
	header, _ := json.Marshal(map[string]string{"alg": "none", "typ": "JWT"})
	claims, _ := json.Marshal(map[string]string{
		"iss": "untrusted-issuer",
		"aud": "untrusted-audience",
		"sub": "00000000-0000-4000-8000-000000000000",
		"sid": "00000000-0000-4000-8000-000000000001",
		"jti": "00000000-0000-4000-8000-000000000002",
	})
	return base64.RawURLEncoding.EncodeToString(header) + "." +
		base64.RawURLEncoding.EncodeToString(claims) + "."
}

func assertRetryAfter(t *testing.T, result httpResult) {
	t.Helper()
	retryAfter, err := strconv.Atoi(result.Header.Get("Retry-After"))
	if err != nil || retryAfter < 1 {
		t.Fatalf("429 response must include a positive Retry-After header, got %q", result.Header.Get("Retry-After"))
	}
}

func mutateJWTSignature(value string) string {
	separator := strings.LastIndexByte(value, '.')
	if separator < 0 || separator == len(value)-1 {
		return value + ".A"
	}
	index := separator + 1
	if value[index] == 'A' {
		return value[:index] + "B" + value[index+1:]
	}
	return value[:index] + "A" + value[index+1:]
}

func mutateOpaqueToken(value string) string {
	if value == "" {
		return "x"
	}
	if value[0] == 'A' {
		return "B" + value[1:]
	}
	return "A" + value[1:]
}
