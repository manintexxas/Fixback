package httpdelivery

import (
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"time"

	"FB/internal/location/domain"
	"FB/internal/location/domain/policy"
	"FB/internal/location/usecase"
)

type LocationHandler struct {
	presence *usecase.PresenceService
	codes    *usecase.LocationCodeService
}

type resolveLocationCodeRequest struct {
	Code string `json:"code"`
}

type evaluatePresenceRequest struct {
	Latitude       float64   `json:"latitude"`
	Longitude      float64   `json:"longitude"`
	AccuracyMeters float64   `json:"accuracy_m"`
	ObservedAt     time.Time `json:"observed_at"`
}

type presenceHTTPResponse struct {
	LocationID string     `json:"location_id"`
	Presence   string     `json:"presence"`
	VerifiedAt *time.Time `json:"verified_at,omitempty"`
	ExpiresAt  *time.Time `json:"expires_at,omitempty"`
}

type apiErrorResponse struct {
	Error apiErrorDetail `json:"error"`
}

type apiErrorDetail struct {
	Code            string                          `json:"code,omitempty"`
	Message         string                          `json:"message"`
	TotalViolations int                             `json:"total_violations,omitempty"`
	Violations      []usecase.LocationCodeViolation `json:"violations,omitempty"`
}

// RegisterLocationRoutes registers the public code resolver and
// principal-protected presence endpoints.
//
// In development, presence endpoints receive the fixed mock principal.
// In other environments, a trusted identity middleware must populate
// the request context using WithPrincipal.

func RegisterLocationRoutes(
	mux *http.ServeMux,
	appEnvironment string,
	presence *usecase.PresenceService,
	codes *usecase.LocationCodeService,
) error {
	if mux == nil || presence == nil || codes == nil {
		return errors.New("location routes require mux and services")
	}

	handler := &LocationHandler{
		presence: presence,
		codes:    codes,
	}

	codeLimiter := newLocationCodeRateLimiter(
		locationCodeResolveLimit,
		locationCodeResolveWindow,
	)

	mux.Handle(
		"POST /api/v1/location-codes/resolve",
		codeLimiter.middleware(
			http.HandlerFunc(handler.resolveLocationCode),
		),
	)

	var evaluateHandler http.Handler = http.HandlerFunc(handler.evaluatePresence)
	var queryHandler http.Handler = http.HandlerFunc(handler.getPresence)

	if appEnvironment == "development" {
		evaluateHandler = withDevelopmentMockPrincipal(evaluateHandler)
		queryHandler = withDevelopmentMockPrincipal(queryHandler)
	}

	mux.Handle(
		"POST /api/v1/locations/{locationID}/presence/evaluate",
		evaluateHandler,
	)

	mux.Handle(
		"GET /api/v1/locations/{locationID}/presence",
		queryHandler,
	)

	return nil
}

func (h *LocationHandler) resolveLocationCode(
	w http.ResponseWriter,
	r *http.Request,
) {
	var request resolveLocationCodeRequest

	if err := decodeLocationJSON(w, r, &request); err != nil {
		writeLocationError(w, err)
		return
	}

	result, err := h.codes.Resolve(r.Context(), request.Code)
	if err != nil {
		writeLocationError(w, err)
		return
	}

	writeLocationJSON(w, http.StatusOK, result)
}

func (h *LocationHandler) evaluatePresence(
	w http.ResponseWriter,
	r *http.Request,
) {
	principalID, ok := principalFromContext(r.Context())
	if !ok {
		writeLocationError(w, domain.ErrForbidden)
		return
	}

	var request evaluatePresenceRequest

	if err := decodeLocationJSON(w, r, &request); err != nil {
		writeLocationError(w, err)
		return
	}

	result, err := h.presence.EvaluatePresence(
		r.Context(),
		usecase.EvaluatePresenceInput{
			PrincipalID: principalID,
			LocationID:  r.PathValue("locationID"),
			Observation: policy.LocationObservation{
				Latitude:       request.Latitude,
				Longitude:      request.Longitude,
				AccuracyMeters: request.AccuracyMeters,
				ObservedAt:     request.ObservedAt,
				Source:         policy.ObservationSourceDeviceGPS,
			},
		},
	)
	if err != nil {
		writeLocationError(w, err)
		return
	}

	response := presenceHTTPResponse{
		LocationID: result.Grant.LocationID,
		Presence:   string(result.ClientStatus),
	}

	if result.ClientStatus == policy.ClientPresenceActive {
		verifiedAt := result.Grant.VerifiedAt
		expiresAt := result.Grant.ExpiresAt

		response.VerifiedAt = &verifiedAt
		response.ExpiresAt = &expiresAt
	}

	writeLocationJSON(w, http.StatusOK, response)
}

func (h *LocationHandler) getPresence(
	w http.ResponseWriter,
	r *http.Request,
) {
	principalID, ok := principalFromContext(r.Context())
	if !ok {
		writeLocationError(w, domain.ErrForbidden)
		return
	}

	result, err := h.presence.GetPresence(
		r.Context(),
		principalID,
		r.PathValue("locationID"),
	)
	if err != nil {
		writeLocationError(w, err)
		return
	}

	writeLocationJSON(w, http.StatusOK, presenceHTTPResponse{
		LocationID: result.LocationID,
		Presence:   string(result.Status),
		VerifiedAt: result.VerifiedAt,
		ExpiresAt:  result.ExpiresAt,
	})
}

func decodeLocationJSON(
	w http.ResponseWriter,
	r *http.Request,
	destination any,
) error {
	r.Body = http.MaxBytesReader(w, r.Body, 8<<10)

	decoder := json.NewDecoder(r.Body)
	decoder.DisallowUnknownFields()

	if err := decoder.Decode(destination); err != nil {
		return fmt.Errorf(
			"%w: invalid JSON request body",
			domain.ErrInvalid,
		)
	}

	var extra any
	if err := decoder.Decode(&extra); !errors.Is(err, io.EOF) {
		return fmt.Errorf(
			"%w: request body must contain one JSON object",
			domain.ErrInvalid,
		)
	}

	return nil
}

func writeLocationJSON(
	w http.ResponseWriter,
	status int,
	value any,
) {
	w.Header().Set("Content-Type", "application/json")
	w.Header().Set("X-Content-Type-Options", "nosniff")
	w.WriteHeader(status)

	_ = json.NewEncoder(w).Encode(value)
}

func writeLocationError(w http.ResponseWriter, err error) {
	var validationErr *usecase.LocationCodeValidationError

	if errors.As(err, &validationErr) {
		writeLocationJSON(w, http.StatusBadRequest, apiErrorResponse{
			Error: apiErrorDetail{
				Code:            "INVALID_LOCATION_CODE",
				Message:         "location code validation failed",
				TotalViolations: validationErr.TotalViolations,
				Violations:      validationErr.Violations,
			},
		})
		return
	}

	status := http.StatusInternalServerError
	message := "internal server error"

	switch {
	case errors.Is(err, domain.ErrInvalid):
		status = http.StatusBadRequest
		message = err.Error()

	case errors.Is(err, domain.ErrNotFound):
		status = http.StatusNotFound
		message = "resource not found"

	case errors.Is(err, domain.ErrConflict):
		status = http.StatusConflict
		message = "resource conflict"

	case errors.Is(err, domain.ErrForbidden):
		status = http.StatusUnauthorized
		message = "principal identity is required"
	}

	writeLocationJSON(w, status, apiErrorResponse{
		Error: apiErrorDetail{
			Message: message,
		},
	})
}
