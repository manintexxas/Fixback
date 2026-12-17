package middleware

import (
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
)

func TestDevelopmentCORSPatchPreflight(t *testing.T) {
	downstreamCalled := false
	handler := DevelopmentCORS(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		downstreamCalled = true
		w.WriteHeader(http.StatusOK)
	}))

	request := httptest.NewRequest(http.MethodOptions, "/v1/account/password", nil)
	request.Header.Set("Origin", "http://localhost:59741")
	request.Header.Set("Access-Control-Request-Method", http.MethodPatch)
	request.Header.Set("Access-Control-Request-Headers", "authorization,content-type")

	response := httptest.NewRecorder()
	handler.ServeHTTP(response, request)

	if response.Code != http.StatusNoContent {
		t.Fatalf("preflight status = %d, want %d", response.Code, http.StatusNoContent)
	}
	if got := response.Header().Get("Access-Control-Allow-Origin"); got != "http://localhost:59741" {
		t.Fatalf("allow-origin = %q, want %q", got, "http://localhost:59741")
	}
	if got := response.Header().Get("Access-Control-Allow-Methods"); !containsCSVValue(got, http.MethodPatch) {
		t.Fatalf("allow-methods = %q, want PATCH to be allowed", got)
	}
	allowedHeaders := response.Header().Get("Access-Control-Allow-Headers")
	for _, want := range []string{"authorization", "content-type"} {
		if !containsCSVValue(allowedHeaders, want) {
			t.Errorf("allow-headers = %q, want %q to be allowed", allowedHeaders, want)
		}
	}
	if downstreamCalled {
		t.Fatal("preflight request must not reach the application handler")
	}
}

func TestDevelopmentCORSForwardsAllowedPatch(t *testing.T) {
	downstreamCalled := false
	handler := DevelopmentCORS(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		downstreamCalled = true
		if r.Method != http.MethodPatch {
			t.Errorf("downstream method = %q, want PATCH", r.Method)
		}
		w.WriteHeader(http.StatusNoContent)
	}))

	request := httptest.NewRequest(http.MethodPatch, "/v1/account/password", nil)
	request.Header.Set("Origin", "http://localhost:59741")

	response := httptest.NewRecorder()
	handler.ServeHTTP(response, request)

	if !downstreamCalled {
		t.Fatal("allowed PATCH request did not reach the application handler")
	}
	if response.Code != http.StatusNoContent {
		t.Fatalf("response status = %d, want %d", response.Code, http.StatusNoContent)
	}
	if got := response.Header().Get("Access-Control-Allow-Origin"); got != "http://localhost:59741" {
		t.Fatalf("allow-origin = %q, want %q", got, "http://localhost:59741")
	}
}

func TestDevelopmentCORSRejectsNonLocalOrigin(t *testing.T) {
	downstreamCalled := false
	handler := DevelopmentCORS(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		downstreamCalled = true
		w.WriteHeader(http.StatusOK)
	}))

	request := httptest.NewRequest(http.MethodOptions, "/v1/account/password", nil)
	request.Header.Set("Origin", "https://example.com")
	request.Header.Set("Access-Control-Request-Method", http.MethodPatch)

	response := httptest.NewRecorder()
	handler.ServeHTTP(response, request)

	if response.Code != http.StatusForbidden {
		t.Fatalf("response status = %d, want %d", response.Code, http.StatusForbidden)
	}
	if downstreamCalled {
		t.Fatal("request from a non-local origin must not reach the application handler")
	}
}

func containsCSVValue(value string, want string) bool {
	for _, item := range strings.Split(value, ",") {
		if strings.EqualFold(strings.TrimSpace(item), want) {
			return true
		}
	}
	return false
}
