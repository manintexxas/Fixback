package internaltest

import (
	"errors"
	"io"
	"net/http"
	"strings"
	"testing"
)

func TestBatch1APIHealth(t *testing.T) {
	api := newBatch1MockAPI(nil)
	defer api.Close()

	response, err := api.Request(
		http.MethodGet,
		"/healthz",
		nil,
	)
	if err != nil {
		t.Fatalf("health request failed: %v", err)
	}
	defer response.Body.Close()

	if response.StatusCode != http.StatusOK {
		t.Fatalf(
			"status = %d, want %d",
			response.StatusCode,
			http.StatusOK,
		)
	}

	body, err := io.ReadAll(response.Body)
	if err != nil {
		t.Fatalf("read response: %v", err)
	}

	if !strings.Contains(string(body), `"status":"ok"`) {
		t.Fatalf("unexpected response body: %s", body)
	}

	if api.database.PingCalls() != 0 {
		t.Fatal("health endpoint must not ping the database")
	}
}

func TestBatch1APIReadinessSuccess(t *testing.T) {
	api := newBatch1MockAPI(nil)
	defer api.Close()

	response, err := api.Request(
		http.MethodGet,
		"/readyz",
		nil,
	)
	if err != nil {
		t.Fatalf("readiness request failed: %v", err)
	}
	defer response.Body.Close()

	if response.StatusCode != http.StatusOK {
		t.Fatalf(
			"status = %d, want %d",
			response.StatusCode,
			http.StatusOK,
		)
	}

	body, err := io.ReadAll(response.Body)
	if err != nil {
		t.Fatalf("read response: %v", err)
	}

	if !strings.Contains(string(body), `"status":"ready"`) {
		t.Fatalf("unexpected response body: %s", body)
	}

	if api.database.PingCalls() != 1 {
		t.Fatalf(
			"database ping calls = %d, want 1",
			api.database.PingCalls(),
		)
	}
}

func TestBatch1APIReadinessFailure(t *testing.T) {
	api := newBatch1MockAPI(
		errors.New("database password must not leak"),
	)
	defer api.Close()

	response, err := api.Request(
		http.MethodGet,
		"/readyz",
		nil,
	)
	if err != nil {
		t.Fatalf("readiness request failed: %v", err)
	}
	defer response.Body.Close()

	if response.StatusCode != http.StatusServiceUnavailable {
		t.Fatalf(
			"status = %d, want %d",
			response.StatusCode,
			http.StatusServiceUnavailable,
		)
	}

	body, err := io.ReadAll(response.Body)
	if err != nil {
		t.Fatalf("read response: %v", err)
	}

	if strings.Contains(string(body), "password") {
		t.Fatalf("database error leaked in response: %s", body)
	}

	if !strings.Contains(string(body), `"status":"unavailable"`) {
		t.Fatalf("unexpected response body: %s", body)
	}
}

func TestBatch1APILegacyLocationDelegation(t *testing.T) {
	api := newBatch1MockAPI(nil)
	defer api.Close()

	response, err := api.Request(
		http.MethodGet,
		"/__test/location-probe",
		nil,
	)
	if err != nil {
		t.Fatalf("legacy location request failed: %v", err)
	}
	defer response.Body.Close()

	if response.StatusCode != http.StatusAccepted {
		t.Fatalf(
			"status = %d, want %d",
			response.StatusCode,
			http.StatusAccepted,
		)
	}

	body, err := io.ReadAll(response.Body)
	if err != nil {
		t.Fatalf("read response: %v", err)
	}

	expected := `{"source":"legacy-location","status":"ok"}`

	if strings.TrimSpace(string(body)) != expected {
		t.Fatalf(
			"body = %q, want %q",
			strings.TrimSpace(string(body)),
			expected,
		)
	}
}

func TestBatch1APIUnknownRoute(t *testing.T) {
	api := newBatch1MockAPI(nil)
	defer api.Close()

	response, err := api.Request(
		http.MethodGet,
		"/unknown-route",
		nil,
	)
	if err != nil {
		t.Fatalf("unknown route request failed: %v", err)
	}
	defer response.Body.Close()

	if response.StatusCode != http.StatusNotFound {
		t.Fatalf(
			"status = %d, want %d",
			response.StatusCode,
			http.StatusNotFound,
		)
	}
}

func TestBatch1APIDevelopmentCORSAllowed(t *testing.T) {
	api := newBatch1MockAPI(nil)
	defer api.Close()

	response, err := api.Request(
		http.MethodGet,
		"/healthz",
		map[string]string{
			"Origin": "http://localhost:5173",
		},
	)
	if err != nil {
		t.Fatalf("CORS request failed: %v", err)
	}
	defer response.Body.Close()

	if response.StatusCode != http.StatusOK {
		t.Fatalf(
			"status = %d, want %d",
			response.StatusCode,
			http.StatusOK,
		)
	}

	if got := response.Header.Get("Access-Control-Allow-Origin"); got != "http://localhost:5173" {
		t.Fatalf("allowed origin = %q", got)
	}
}

func TestBatch1APIDevelopmentCORSRejectsUntrustedOrigin(t *testing.T) {
	api := newBatch1MockAPI(nil)
	defer api.Close()

	response, err := api.Request(
		http.MethodGet,
		"/healthz",
		map[string]string{
			"Origin": "https://untrusted.example",
		},
	)
	if err != nil {
		t.Fatalf("CORS request failed: %v", err)
	}
	defer response.Body.Close()

	if response.StatusCode != http.StatusForbidden {
		t.Fatalf(
			"status = %d, want %d",
			response.StatusCode,
			http.StatusForbidden,
		)
	}
}

func TestBatch1APIDevelopmentCORSPreflight(t *testing.T) {
	api := newBatch1MockAPI(nil)
	defer api.Close()

	response, err := api.Request(
		http.MethodOptions,
		"/healthz",
		map[string]string{
			"Origin":                         "http://localhost:5173",
			"Access-Control-Request-Method": "POST",
		},
	)
	if err != nil {
		t.Fatalf("preflight request failed: %v", err)
	}
	defer response.Body.Close()

	if response.StatusCode != http.StatusNoContent {
		t.Fatalf(
			"status = %d, want %d",
			response.StatusCode,
			http.StatusNoContent,
		)
	}

	if got := response.Header.Get("Access-Control-Allow-Origin"); got != "http://localhost:5173" {
		t.Fatalf("allowed origin = %q", got)
	}

	if got := response.Header.Get("Access-Control-Allow-Methods"); !strings.Contains(got, "POST") {
		t.Fatalf("allowed methods = %q, want POST", got)
	}
}

func TestBatch1APINativeRequestWithoutOrigin(t *testing.T) {
	api := newBatch1MockAPI(nil)
	defer api.Close()

	response, err := api.Request(
		http.MethodGet,
		"/healthz",
		nil,
	)
	if err != nil {
		t.Fatalf("native request failed: %v", err)
	}
	defer response.Body.Close()

	if response.StatusCode != http.StatusOK {
		t.Fatalf(
			"status = %d, want %d",
			response.StatusCode,
			http.StatusOK,
		)
	}
}

func TestBatch1APIRecovery(t *testing.T) {
	api := newBatch1MockAPI(nil)
	defer api.Close()

	response, err := api.Request(
		http.MethodGet,
		"/__test/panic",
		nil,
	)
	if err != nil {
		t.Fatalf("panic recovery request failed: %v", err)
	}
	defer response.Body.Close()

	if response.StatusCode != http.StatusInternalServerError {
		t.Fatalf(
			"status = %d, want %d",
			response.StatusCode,
			http.StatusInternalServerError,
		)
	}
}
