package login_flow

import (
	"context"
	"net/http"
	"os"
	"testing"
	"time"
)

// FuzzLoginHTTPBoundary sends bounded, mutated request bodies to an isolated API instance.
// Enable it explicitly because fuzzing produces many requests and can affect rate limits.
func FuzzLoginHTTPBoundary(f *testing.F) {
	f.Add([]byte(`{"username":`))
	f.Add([]byte(`{"username":"","password":""}`))
	f.Add([]byte(`{"username":"x","password":"y","unexpected":true}`))

	f.Fuzz(func(t *testing.T, body []byte) {
		if os.Getenv("LOGIN_FLOW_ENABLE_FUZZING") != "true" {
			t.Skip("set LOGIN_FLOW_ENABLE_FUZZING=true on an isolated API instance")
		}
		if len(body) > 32*1024 {
			t.Skip()
		}
		baseURL, err := loadTargetOnly()
		if err != nil {
			t.Fatal(err)
		}
		env := &testEnvironment{cfg: suiteConfig{baseURL: baseURL}, client: newHTTPClient()}
		defer func() {
			if transport, ok := env.client.Transport.(*http.Transport); ok {
				transport.CloseIdleConnections()
			}
		}()
		ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
		defer cancel()

		result, err := env.requestBytes(ctx, http.MethodPost, loginPath, body, nil)
		if err != nil {
			t.Fatalf("request failed or server did not respond safely: %v", err)
		}
		switch result.StatusCode {
		case http.StatusBadRequest, http.StatusUnauthorized, http.StatusRequestEntityTooLarge, http.StatusUnprocessableEntity, http.StatusTooManyRequests:
		default:
			t.Fatalf("fuzz payload produced an unexpected HTTP %d response: %s", result.StatusCode, string(result.Body))
		}
	})
}

// FuzzRefreshTokenBoundary probes token parsing without intentionally creating sessions.
func FuzzRefreshTokenBoundary(f *testing.F) {
	f.Add("")
	f.Add("not-a-token")
	f.Add("....")
	f.Add("AABBCCDDEEFF")

	f.Fuzz(func(t *testing.T, token string) {
		if os.Getenv("LOGIN_FLOW_ENABLE_FUZZING") != "true" {
			t.Skip("set LOGIN_FLOW_ENABLE_FUZZING=true on an isolated API instance")
		}
		if len(token) > 12*1024 {
			t.Skip()
		}
		baseURL, err := loadTargetOnly()
		if err != nil {
			t.Fatal(err)
		}
		env := &testEnvironment{cfg: suiteConfig{baseURL: baseURL}, client: newHTTPClient()}
		defer func() {
			if transport, ok := env.client.Transport.(*http.Transport); ok {
				transport.CloseIdleConnections()
			}
		}()
		ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
		defer cancel()

		result, err := env.requestJSON(ctx, http.MethodPost, refreshPath, map[string]string{"refresh_token": token}, nil)
		if err != nil {
			t.Fatalf("request failed or server did not respond safely: %v", err)
		}
		if result.StatusCode != http.StatusBadRequest && result.StatusCode != http.StatusUnauthorized && result.StatusCode != http.StatusRequestEntityTooLarge && result.StatusCode != http.StatusTooManyRequests {
			t.Fatalf("fuzz token produced an unexpected HTTP %d response: %s", result.StatusCode, string(result.Body))
		}
	})
}
