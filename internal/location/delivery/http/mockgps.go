package httpdelivery

import (
	"encoding/json"
	"errors"
	"fmt"
	"net/http"
	"time"

	"FB/internal/location/mockgps"
)

type MockGPSHandler struct {
	simulator *mockgps.Simulator
}

func RegisterMockGPSRoutes(
	mux *http.ServeMux,
	appEnvironment string,
	simulator *mockgps.Simulator,
) error {
	if appEnvironment != "development" {
		return errors.New("mock GPS routes are only allowed in development")
	}

	if mux == nil || simulator == nil {
		return errors.New("mock GPS handler requires mux and simulator")
	}

	handler := &MockGPSHandler{simulator: simulator}

	mux.HandleFunc(
		"POST /_dev/location-simulator/start",
		handler.start,
	)

	mux.HandleFunc(
		"POST /_dev/location-simulator/pause",
		handler.pause,
	)

	mux.HandleFunc(
		"POST /_dev/location-simulator/resume",
		handler.resume,
	)

	mux.HandleFunc(
		"POST /_dev/location-simulator/stop",
		handler.stop,
	)

	mux.HandleFunc(
		"GET /_dev/location-simulator/status",
		handler.status,
	)

	mux.HandleFunc(
		"GET /_dev/location-simulator/stream",
		handler.stream,
	)

	return nil
}

func (h *MockGPSHandler) start(w http.ResponseWriter, r *http.Request) {
	if err := h.simulator.Start(); err != nil {
		writeMockError(w, http.StatusConflict, err.Error())
		return
	}

	writeMockJSON(w, http.StatusOK, h.simulator.Snapshot())
}

func (h *MockGPSHandler) pause(w http.ResponseWriter, r *http.Request) {
	if err := h.simulator.Pause(); err != nil {
		writeMockError(w, http.StatusConflict, err.Error())
		return
	}

	writeMockJSON(w, http.StatusOK, h.simulator.Snapshot())
}

func (h *MockGPSHandler) resume(w http.ResponseWriter, r *http.Request) {
	if err := h.simulator.Resume(); err != nil {
		writeMockError(w, http.StatusConflict, err.Error())
		return
	}

	writeMockJSON(w, http.StatusOK, h.simulator.Snapshot())
}

func (h *MockGPSHandler) stop(w http.ResponseWriter, r *http.Request) {
	h.simulator.Stop()
	writeMockJSON(w, http.StatusOK, h.simulator.Snapshot())
}

func (h *MockGPSHandler) status(w http.ResponseWriter, r *http.Request) {
	writeMockJSON(w, http.StatusOK, h.simulator.Snapshot())
}

func (h *MockGPSHandler) stream(w http.ResponseWriter, r *http.Request) {
	flusher, ok := w.(http.Flusher)
	if !ok {
		writeMockError(w, http.StatusInternalServerError, "streaming is unsupported")
		return
	}

	w.Header().Set("Content-Type", "text/event-stream")
	w.Header().Set("Cache-Control", "no-cache, no-store")
	w.Header().Set("Connection", "keep-alive")
	w.Header().Set("X-Accel-Buffering", "no")

	w.WriteHeader(http.StatusOK)
	_, _ = fmt.Fprint(w, ": connected\n\n")
	flusher.Flush()

	positions := h.simulator.Subscribe(r.Context())
	heartbeat := time.NewTicker(15 * time.Second)
	defer heartbeat.Stop()

	for {
		select {
		case <-r.Context().Done():
			return

		case position := <-positions:
			payload, err := json.Marshal(position)
			if err != nil {
				continue
			}

			if _, err := fmt.Fprintf(
				w,
				"event: location.position\ndata: %s\n\n",
				payload,
			); err != nil {
				return
			}

			flusher.Flush()

		case <-heartbeat.C:
			if _, err := fmt.Fprint(w, ": heartbeat\n\n"); err != nil {
				return
			}

			flusher.Flush()
		}
	}
}

func writeMockJSON(w http.ResponseWriter, status int, value any) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(value)
}

func writeMockError(w http.ResponseWriter, status int, message string) {
	writeMockJSON(w, status, map[string]any{
		"error": map[string]string{
			"message": message,
		},
	})
}
