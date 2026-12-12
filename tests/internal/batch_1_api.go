package internaltest

import (
	"context"
	"net/http"
	"net/http/httptest"
	"sync/atomic"

	httpmiddleware "FB/internal/transport/http/middleware"
	apirouter "FB/internal/transport/http/router"
)

type batch1MockDatabase struct {
	pingError error
	pingCalls atomic.Int64
}

func newBatch1MockDatabase(pingError error) *batch1MockDatabase {
	return &batch1MockDatabase{
		pingError: pingError,
	}
}

func (m *batch1MockDatabase) Ping(ctx context.Context) error {
	m.pingCalls.Add(1)

	if err := ctx.Err(); err != nil {
		return err
	}

	return m.pingError
}

func (m *batch1MockDatabase) PingCalls() int64 {
	return m.pingCalls.Load()
}

type batch1MockAPI struct {
	server   *httptest.Server
	database *batch1MockDatabase
}

func newBatch1MockAPI(databaseError error) *batch1MockAPI {
	database := newBatch1MockDatabase(databaseError)

	legacyMux := http.NewServeMux()

	legacyMux.HandleFunc(
		"GET /__test/location-probe",
		func(w http.ResponseWriter, _ *http.Request) {
			w.Header().Set("Content-Type", "application/json")
			w.WriteHeader(http.StatusAccepted)

			_, _ = w.Write([]byte(
				`{"source":"legacy-location","status":"ok"}`,
			))
		},
	)

	legacyMux.HandleFunc(
		"GET /__test/panic",
		func(http.ResponseWriter, *http.Request) {
			panic("batch 1 recovery test")
		},
	)

	ginRouter := apirouter.New(
		"test",
		legacyMux,
		database,
	)

	var handler http.Handler = ginRouter

	handler = httpmiddleware.DevelopmentCORS(handler)

	server := httptest.NewServer(handler)

	return &batch1MockAPI{
		server:   server,
		database: database,
	}
}

func (api *batch1MockAPI) Close() {
	if api != nil && api.server != nil {
		api.server.Close()
	}
}

func (api *batch1MockAPI) Request(
	method string,
	path string,
	headers map[string]string,
) (*http.Response, error) {
	request, err := http.NewRequest(
		method,
		api.server.URL+path,
		nil,
	)
	if err != nil {
		return nil, err
	}

	for key, value := range headers {
		request.Header.Set(key, value)
	}

	return api.server.Client().Do(request)
}
