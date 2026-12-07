package httpdelivery

import (
	"bytes"
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"testing"
	"time"

	"FB/internal/location/domain"
	"FB/internal/location/domain/policy"
	"FB/internal/location/usecase"
	"FB/internal/platform/sanitizer"
)

const (
	httpTestPrincipalID = "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa"
	httpTestLocationID  = "11111111-1111-4111-8111-111111111111"
	httpTestGeofenceID  = "22222222-2222-4222-8222-222222222222"
)

type httpPresenceRepository struct {
	saved domain.PresenceGrant
}

func (f *httpPresenceRepository) GetPresenceGrant(
	_ context.Context,
	_, _ string,
) (domain.PresenceGrant, error) {
	return domain.PresenceGrant{}, domain.ErrNotFound
}

func (f *httpPresenceRepository) SavePresenceGrant(
	_ context.Context,
	grant domain.PresenceGrant,
) (domain.PresenceGrant, error) {
	grant.ID = "33333333-3333-4333-8333-333333333333"
	f.saved = grant

	return grant, nil
}

type httpPresenceTargets struct{}

func (httpPresenceTargets) GetPresenceTargets(
	_ context.Context,
	locationID string,
	_ time.Time,
) (domain.PresenceTarget, error) {
	return domain.PresenceTarget{
		LocationID:  locationID,
		GeofenceIDs: []string{httpTestGeofenceID},
	}, nil
}

type httpGeofenceEvaluator struct{}

func (httpGeofenceEvaluator) SignedDistance(
	_ context.Context,
	_ string,
	_ domain.Coordinate,
) (float64, error) {
	return 30, nil
}

type httpLocationCodeRepository struct{}

func (httpLocationCodeRepository) CreateLocationCode(
	context.Context,
	string,
	[32]byte,
	*time.Time,
	time.Time,
) (domain.LocationCode, error) {
	return domain.LocationCode{}, domain.ErrNotFound
}

func (httpLocationCodeRepository) ResolveLocationCode(
	context.Context,
	[32]byte,
	time.Time,
) (domain.LocationCodeResolution, error) {
	return domain.LocationCodeResolution{
		CodeID:          "44444444-4444-4444-8444-444444444444",
		AccessPointID:   "55555555-5555-4555-8555-555555555555",
		AccessPointName: "Main Entrance",
		AccessType:      "QR",
		LocationID:      httpTestLocationID,
		LocationName:    "FIXBACK Test Location",
		LocationType:    domain.LocationZone,
	}, nil
}

func (httpLocationCodeRepository) RevokeLocationCode(
	context.Context,
	string,
	time.Time,
) (domain.LocationCode, error) {
	return domain.LocationCode{}, domain.ErrNotFound
}

func newHTTPTestMux(
	t *testing.T,
	environment string,
	presenceRepo *httpPresenceRepository,
) *http.ServeMux {
	t.Helper()

	presence, err := usecase.NewPresenceService(
		presenceRepo,
		httpPresenceTargets{},
		httpGeofenceEvaluator{},
		usecase.PresenceServiceConfig{
			Observation: policy.ObservationPolicy{
				MaxAge:        time.Minute,
				MaxFutureSkew: 5 * time.Second,
			},
			Geofence: policy.GeofencePolicy{
				EnterMarginMeters: 5,
				ExitMarginMeters:  10,
				MaxAccuracyMeters: 50,
			},
			Presence: policy.PresencePolicy{
				GrantTTL: 5 * time.Minute,
			},
			PolicyVersion: "presence-v1",
		},
	)
	if err != nil {
		t.Fatal(err)
	}

	codeValidator, err := sanitizer.New(sanitizer.DefaultProfiles())
	if err != nil {
		t.Fatal(err)
	}

	codes, err := usecase.NewLocationCodeService(
		httpLocationCodeRepository{},
		time.Hour,
		codeValidator,
	)
	if err != nil {
		t.Fatal(err)
	}
	mux := http.NewServeMux()

	if err := RegisterLocationRoutes(
		mux,
		environment,
		presence,
		codes,
	); err != nil {
		t.Fatal(err)
	}

	return mux
}

func TestDevelopmentPresenceUsesBackendMockPrincipal(t *testing.T) {
	repo := &httpPresenceRepository{}
	mux := newHTTPTestMux(t, "development", repo)

	observedAt := time.Now().UTC().Add(-time.Second)

	body, err := json.Marshal(map[string]any{
		"latitude":    -6.2,
		"longitude":   106.8,
		"accuracy_m":  5,
		"observed_at": observedAt,
	})
	if err != nil {
		t.Fatal(err)
	}

	request := httptest.NewRequest(
		http.MethodPost,
		"/api/v1/locations/"+httpTestLocationID+"/presence/evaluate",
		bytes.NewReader(body),
	)

	request.Header.Set("Content-Type", "application/json")
	request.Header.Set("X-User-ID", "99999999-9999-4999-8999-999999999999")

	recorder := httptest.NewRecorder()
	mux.ServeHTTP(recorder, request)

	if recorder.Code != http.StatusOK {
		t.Fatalf(
			"status = %d, body = %s; want 200",
			recorder.Code,
			recorder.Body.String(),
		)
	}

	if repo.saved.PrincipalID != httpTestPrincipalID {
		t.Fatalf(
			"saved principal = %q, want backend mock principal %q",
			repo.saved.PrincipalID,
			httpTestPrincipalID,
		)
	}

	var response presenceHTTPResponse
	if err := json.Unmarshal(recorder.Body.Bytes(), &response); err != nil {
		t.Fatal(err)
	}

	if response.Presence != "ACTIVE" {
		t.Fatalf("presence = %q, want ACTIVE", response.Presence)
	}
}

func TestProductionPresenceRejectsClientIdentityHeader(t *testing.T) {
	repo := &httpPresenceRepository{}
	mux := newHTTPTestMux(t, "production", repo)

	request := httptest.NewRequest(
		http.MethodGet,
		"/api/v1/locations/"+httpTestLocationID+"/presence",
		nil,
	)

	request.Header.Set("X-User-ID", httpTestPrincipalID)

	recorder := httptest.NewRecorder()
	mux.ServeHTTP(recorder, request)

	if recorder.Code != http.StatusUnauthorized {
		t.Fatalf(
			"status = %d, body = %s; want 401",
			recorder.Code,
			recorder.Body.String(),
		)
	}

	if repo.saved.ID != "" {
		t.Fatal("unauthorized request must not persist presence")
	}
}

func TestLocationCodeResolverIsPublic(t *testing.T) {
	mux := newHTTPTestMux(
		t,
		"production",
		&httpPresenceRepository{},
	)

	body := []byte(`{"code":"AAAAAAAA"}`)

	request := httptest.NewRequest(
		http.MethodPost,
		"/api/v1/location-codes/resolve",
		bytes.NewReader(body),
	)

	request.Header.Set("Content-Type", "application/json")

	recorder := httptest.NewRecorder()
	mux.ServeHTTP(recorder, request)

	if recorder.Code != http.StatusOK {
		t.Fatalf(
			"status = %d, body = %s; want 200",
			recorder.Code,
			recorder.Body.String(),
		)
	}

	var response domain.LocationCodeResolution
	if err := json.Unmarshal(recorder.Body.Bytes(), &response); err != nil {
		t.Fatal(err)
	}

	if response.LocationID != httpTestLocationID {
		t.Fatalf(
			"location ID = %q, want %q",
			response.LocationID,
			httpTestLocationID,
		)
	}
}

func TestPresenceRejectsUnknownRequestFields(t *testing.T) {
	mux := newHTTPTestMux(
		t,
		"development",
		&httpPresenceRepository{},
	)

	body := []byte(`{
		"latitude": -6.2,
		"longitude": 106.8,
		"accuracy_m": 5,
		"observed_at": "2026-12-07T10:00:00Z",
		"principal_id": "99999999-9999-4999-8999-999999999999",
		"status": "ACTIVE"
	}`)

	request := httptest.NewRequest(
		http.MethodPost,
		"/api/v1/locations/"+httpTestLocationID+"/presence/evaluate",
		bytes.NewReader(body),
	)

	recorder := httptest.NewRecorder()
	mux.ServeHTTP(recorder, request)

	if recorder.Code != http.StatusBadRequest {
		t.Fatalf(
			"status = %d, body = %s; want 400",
			recorder.Code,
			recorder.Body.String(),
		)
	}
}

func TestLocationCodeResolverReturnsBatchViolations(t *testing.T) {
	mux := newHTTPTestMux(
		t,
		"production",
		&httpPresenceRepository{},
	)

	body := []byte(`{"code":"AB !"}`)

	request := httptest.NewRequest(
		http.MethodPost,
		"/api/v1/location-codes/resolve",
		bytes.NewReader(body),
	)
	request.Header.Set("Content-Type", "application/json")

	recorder := httptest.NewRecorder()
	mux.ServeHTTP(recorder, request)

	if recorder.Code != http.StatusBadRequest {
		t.Fatalf(
			"status = %d, body = %s; want 400",
			recorder.Code,
			recorder.Body.String(),
		)
	}

	var response apiErrorResponse
	if err := json.Unmarshal(recorder.Body.Bytes(), &response); err != nil {
		t.Fatal(err)
	}

	if response.Error.Code != "INVALID_LOCATION_CODE" {
		t.Fatalf(
			"error code = %q, want INVALID_LOCATION_CODE",
			response.Error.Code,
		)
	}

	if response.Error.TotalViolations <= 1 {
		t.Fatalf(
			"total violations = %d, want multiple violations",
			response.Error.TotalViolations,
		)
	}

	if len(response.Error.Violations) <= 1 {
		t.Fatalf(
			"violations = %+v, want multiple violation categories",
			response.Error.Violations,
		)
	}
}
