package router

import (
	"context"
	"errors"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
)

type fakePinger struct {
	err error
}

func (f fakePinger) Ping(context.Context) error {
	return f.err
}

func TestHealthzReturnsOK(t *testing.T) {
	handler := New("test", nil, nil)

	recorder := httptest.NewRecorder()
	request := httptest.NewRequest(
		http.MethodGet,
		"/healthz",
		nil,
	)

	handler.ServeHTTP(recorder, request)

	if recorder.Code != http.StatusOK {
		t.Fatalf("status = %d, want %d", recorder.Code, http.StatusOK)
	}

	if got := strings.TrimSpace(recorder.Body.String()); got != `{"status":"ok"}` {
		t.Fatalf("body = %q, want status ok", got)
	}
}

func TestReadyzReturnsReady(t *testing.T) {
	handler := New("test", nil, fakePinger{})

	recorder := httptest.NewRecorder()
	request := httptest.NewRequest(
		http.MethodGet,
		"/readyz",
		nil,
	)

	handler.ServeHTTP(recorder, request)

	if recorder.Code != http.StatusOK {
		t.Fatalf("status = %d, want %d", recorder.Code, http.StatusOK)
	}

	if got := strings.TrimSpace(recorder.Body.String()); got != `{"status":"ready"}` {
		t.Fatalf("body = %q, want status ready", got)
	}
}

func TestReadyzReturnsUnavailableOnDatabaseError(t *testing.T) {
	handler := New(
		"test",
		nil,
		fakePinger{
			err: errors.New("database unavailable"),
		},
	)

	recorder := httptest.NewRecorder()
	request := httptest.NewRequest(
		http.MethodGet,
		"/readyz",
		nil,
	)

	handler.ServeHTTP(recorder, request)

	if recorder.Code != http.StatusServiceUnavailable {
		t.Fatalf(
			"status = %d, want %d",
			recorder.Code,
			http.StatusServiceUnavailable,
		)
	}
}

func TestReadyzReturnsUnavailableWithoutDatabase(t *testing.T) {
	handler := New("test", nil, nil)

	recorder := httptest.NewRecorder()
	request := httptest.NewRequest(
		http.MethodGet,
		"/readyz",
		nil,
	)

	handler.ServeHTTP(recorder, request)

	if recorder.Code != http.StatusServiceUnavailable {
		t.Fatalf(
			"status = %d, want %d",
			recorder.Code,
			http.StatusServiceUnavailable,
		)
	}
}

func TestNoRouteDelegatesToLegacyHandler(t *testing.T) {
	legacy := http.NewServeMux()

	legacy.HandleFunc(
		"/v1/locations/test",
		func(w http.ResponseWriter, _ *http.Request) {
			w.WriteHeader(http.StatusAccepted)
			_, _ = w.Write([]byte(`{"source":"legacy-location"}`))
		},
	)

	handler := New("test", legacy, fakePinger{})

	recorder := httptest.NewRecorder()
	request := httptest.NewRequest(
		http.MethodGet,
		"/v1/locations/test",
		nil,
	)

	handler.ServeHTTP(recorder, request)

	if recorder.Code != http.StatusAccepted {
		t.Fatalf(
			"status = %d, want %d",
			recorder.Code,
			http.StatusAccepted,
		)
	}

	if got, want := recorder.Body.String(), `{"source":"legacy-location"}`; got != want {
		t.Fatalf("body = %q, want %q", got, want)
	}
}

func TestNoRouteReturnsJSONNotFound(t *testing.T) {
	handler := New("test", nil, fakePinger{})

	recorder := httptest.NewRecorder()
	request := httptest.NewRequest(
		http.MethodGet,
		"/unknown",
		nil,
	)

	handler.ServeHTTP(recorder, request)

	if recorder.Code != http.StatusNotFound {
		t.Fatalf(
			"status = %d, want %d",
			recorder.Code,
			http.StatusNotFound,
		)
	}

	if got := strings.TrimSpace(recorder.Body.String()); got != `{"error":"not_found"}` {
		t.Fatalf("body = %q, want not_found", got)
	}
}
