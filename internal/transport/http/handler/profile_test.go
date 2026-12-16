package handler

import (
	"context"
	"encoding/json"
	"errors"
	"net/http"
	"net/http/httptest"
	"strings"
	"time"
	"testing"

	domainprofile "FB/internal/domain/profile"
	"FB/internal/domain/identity"
	"FB/internal/platform/security/token"
	httpmiddleware "FB/internal/transport/http/middleware"

	"github.com/gin-gonic/gin"
)

const profileTestUserID = "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa"

type profileReaderStub struct {
	account    domainprofile.CurrentProfile
	err        error
	photoState    domainprofile.ProfilePhotoCooldown
	photoErr      error
	locationState domainprofile.ProfileLocationUpdate
	locationErr   error
	locationLabel string
	userID        string
}

func (s *profileReaderStub) ChangeProfilePhoto(
	_ context.Context,
	userID string,
) (domainprofile.ProfilePhotoCooldown, error) {
	s.userID = userID
	return s.photoState, s.photoErr
}

func (s *profileReaderStub) UpdateProfileLocation(
	_ context.Context,
	userID string,
	locationLabel string,
) (domainprofile.ProfileLocationUpdate, error) {
	s.userID = userID
	s.locationLabel = locationLabel
	return s.locationState, s.locationErr
}

func (s *profileReaderStub) FindActiveProfileByID(_ context.Context, userID string) (domainprofile.CurrentProfile, error) {
	s.userID = userID
	return s.account, s.err
}

type profileTokenVerifierStub struct {
	claims token.Claims
	err    error
}

func (s profileTokenVerifierStub) Verify(_ string) (token.Claims, error) {
	return s.claims, s.err
}

func newProfileTestRouter(
	t *testing.T,
	reader currentProfileReader,
	verifier httpmiddleware.AccessTokenVerifier,
) *gin.Engine {
	t.Helper()
	gin.SetMode(gin.TestMode)

	profileHandler, err := NewProfileHandler(reader, verifier, nil)
	if err != nil {
		t.Fatalf("NewProfileHandler() error = %v", err)
	}
	router := gin.New()
	profileHandler.RegisterRoutes(router)
	return router
}

func TestProfileCurrentAccountReturnsAuthenticatedAccount(t *testing.T) {
	reader := &profileReaderStub{
		account: domainprofile.CurrentProfile{
			UserID:   profileTestUserID,
			Username: "endruw",
			Statistics: domainprofile.Statistics{
				Posts: domainprofile.StatisticSnapshot{
					DisplayCount: 50,
					SeasonActual: 12,
				},
			},
		},
	}
	verifier := profileTokenVerifierStub{
		claims: token.Claims{
			Subject:         profileTestUserID,
			SessionFamilyID: "test-session-family",
		},
	}
	router := newProfileTestRouter(t, reader, verifier)

	request := httptest.NewRequest(http.MethodGet, "/v1/profile/me", nil)
	request.Header.Set("Authorization", "Bearer valid-access-token")
	response := httptest.NewRecorder()
	router.ServeHTTP(response, request)

	if response.Code != http.StatusOK {
		t.Fatalf("status = %d, want %d; body=%s", response.Code, http.StatusOK, response.Body.String())
	}
	if reader.userID != profileTestUserID {
		t.Fatalf("repository user ID = %q, want verified principal %q", reader.userID, profileTestUserID)
	}

	var payload currentProfileResponse
	if err := json.Unmarshal(response.Body.Bytes(), &payload); err != nil {
		t.Fatalf("decode response: %v", err)
	}
	if payload.Data.UserID != profileTestUserID {
		t.Fatalf("user ID = %q, want %q", payload.Data.UserID, profileTestUserID)
	}
	if payload.Data.Username != "endruw" {
		t.Fatalf("username = %q, want endruw", payload.Data.Username)
	}
	if payload.Data.Statistics.Posts.DisplayCount != 50 {
		t.Fatalf("display count = %d, want 50", payload.Data.Statistics.Posts.DisplayCount)
	}
	if payload.Data.Statistics.Posts.SeasonActual != 12 {
		t.Fatalf("Season Actual = %d, want 12", payload.Data.Statistics.Posts.SeasonActual)
	}
}

func TestProfileCurrentAccountRequiresAuthentication(t *testing.T) {
	reader := &profileReaderStub{}
	router := newProfileTestRouter(
		t,
		reader,
		profileTokenVerifierStub{err: token.ErrInvalidAccessToken},
	)

	request := httptest.NewRequest(http.MethodGet, "/v1/profile/me", nil)
	response := httptest.NewRecorder()
	router.ServeHTTP(response, request)

	if response.Code != http.StatusUnauthorized {
		t.Fatalf("status = %d, want %d", response.Code, http.StatusUnauthorized)
	}
	if reader.userID != "" {
		t.Fatalf("repository called without authentication: user ID %q", reader.userID)
	}
}

func TestProfileCurrentAccountDoesNotReturnMissingAccount(t *testing.T) {
	reader := &profileReaderStub{err: identity.ErrUserNotFound}
	verifier := profileTokenVerifierStub{
		claims: token.Claims{
			Subject:         profileTestUserID,
			SessionFamilyID: "test-session-family",
		},
	}
	router := newProfileTestRouter(t, reader, verifier)

	request := httptest.NewRequest(http.MethodGet, "/v1/profile/me", nil)
	request.Header.Set("Authorization", "Bearer valid-access-token")
	response := httptest.NewRecorder()
	router.ServeHTTP(response, request)

	if response.Code != http.StatusNotFound {
		t.Fatalf("status = %d, want %d", response.Code, http.StatusNotFound)
	}
}

func TestProfileCurrentAccountHidesRepositoryFailure(t *testing.T) {
	reader := &profileReaderStub{err: errors.New("database details must not leak")}
	verifier := profileTokenVerifierStub{
		claims: token.Claims{
			Subject:         profileTestUserID,
			SessionFamilyID: "test-session-family",
		},
	}
	router := newProfileTestRouter(t, reader, verifier)

	request := httptest.NewRequest(http.MethodGet, "/v1/profile/me", nil)
	request.Header.Set("Authorization", "Bearer valid-access-token")
	response := httptest.NewRecorder()
	router.ServeHTTP(response, request)

	if response.Code != http.StatusServiceUnavailable {
		t.Fatalf("status = %d, want %d", response.Code, http.StatusServiceUnavailable)
	}
	if strings.Contains(response.Body.String(), "database details") {
		t.Fatalf("internal database error leaked: %s", response.Body.String())
	}
}


func TestProfilePhotoChangeConsumesCooldownForAuthenticatedAccount(t *testing.T) {
	now := time.Date(2026, 12, 17, 4, 0, 0, 0, time.UTC)
	next := now.Add(14 * 24 * time.Hour)
	reader := &profileReaderStub{
		photoState: domainprofile.ProfilePhotoCooldown{
			ServerNow:       now,
			LastChangedAt:   &now,
			NextAvailableAt: &next,
			CanChange:       false,
		},
	}
	verifier := profileTokenVerifierStub{
		claims: token.Claims{
			Subject:         profileTestUserID,
			SessionFamilyID: "test-session-family",
		},
	}
	router := newProfileTestRouter(t, reader, verifier)

	request := httptest.NewRequest(http.MethodPost, "/v1/profile/photo-change", nil)
	request.Header.Set("Authorization", "Bearer valid-access-token")
	response := httptest.NewRecorder()
	router.ServeHTTP(response, request)

	if response.Code != http.StatusOK {
		t.Fatalf("status = %d, want %d; body=%s", response.Code, http.StatusOK, response.Body.String())
	}
	if reader.userID != profileTestUserID {
		t.Fatalf("repository user ID = %q, want authenticated user %q", reader.userID, profileTestUserID)
	}

	var payload currentProfilePhotoChangeResponse
	if err := json.Unmarshal(response.Body.Bytes(), &payload); err != nil {
		t.Fatalf("decode photo change response: %v", err)
	}
	if payload.Data.NextAvailableAt == nil || !payload.Data.NextAvailableAt.Equal(next) {
		t.Fatalf("next available = %v, want %v", payload.Data.NextAvailableAt, next)
	}
}

func TestProfilePhotoChangeReturnsCooldownStateWhenStillRestricted(t *testing.T) {
	now := time.Date(2026, 12, 17, 4, 0, 0, 0, time.UTC)
	next := now.Add(7 * 24 * time.Hour)
	reader := &profileReaderStub{
		photoState: domainprofile.ProfilePhotoCooldown{
			ServerNow:       now,
			LastChangedAt:   &now,
			NextAvailableAt: &next,
			CanChange:       false,
		},
		photoErr: domainprofile.ErrProfilePhotoCooldownActive,
	}
	verifier := profileTokenVerifierStub{
		claims: token.Claims{
			Subject:         profileTestUserID,
			SessionFamilyID: "test-session-family",
		},
	}
	router := newProfileTestRouter(t, reader, verifier)

	request := httptest.NewRequest(http.MethodPost, "/v1/profile/photo-change", nil)
	request.Header.Set("Authorization", "Bearer valid-access-token")
	response := httptest.NewRecorder()
	router.ServeHTTP(response, request)

	if response.Code != http.StatusTooManyRequests {
		t.Fatalf("status = %d, want %d; body=%s", response.Code, http.StatusTooManyRequests, response.Body.String())
	}
	var payload map[string]json.RawMessage
	if err := json.Unmarshal(response.Body.Bytes(), &payload); err != nil {
		t.Fatalf("decode cooldown response: %v", err)
	}
	if string(payload["error"]) != `"profile_photo_cooldown_active"` {
		t.Fatalf("error = %s, want profile_photo_cooldown_active", payload["error"])
	}
	if len(payload["data"]) == 0 {
		t.Fatal("cooldown response must include server timestamps")
	}
}

func TestSetProfileLocationUpdatesAuthenticatedAccount(t *testing.T) {
	now := time.Date(2026, 12, 17, 4, 0, 0, 0, time.UTC)
	next := now.Add(14 * 24 * time.Hour)
	reader := &profileReaderStub{
		locationState: domainprofile.ProfileLocationUpdate{
			LocationLabel: "Jakarta Timur",
			LocationCooldown: domainprofile.ProfileLocationCooldown{
				ServerNow:       now,
				LastChangedAt:   &now,
				NextAvailableAt: &next,
				CanChange:       false,
			},
		},
	}
	verifier := profileTokenVerifierStub{
		claims: token.Claims{
			Subject:         profileTestUserID,
			SessionFamilyID: "test-session-family",
		},
	}
	router := newProfileTestRouter(t, reader, verifier)

	request := httptest.NewRequest(
		http.MethodPatch,
		"/v1/profile/location",
		strings.NewReader(`{"location_label":"  Jakarta Timur  "}`),
	)
	request.Header.Set("Authorization", "Bearer valid-access-token")
	request.Header.Set("Content-Type", "application/json")
	response := httptest.NewRecorder()
	router.ServeHTTP(response, request)

	if response.Code != http.StatusOK {
		t.Fatalf("status = %d, want %d; body=%s", response.Code, http.StatusOK, response.Body.String())
	}
	if reader.userID != profileTestUserID {
		t.Fatalf("repository user ID = %q, want authenticated user %q", reader.userID, profileTestUserID)
	}
	if reader.locationLabel != "Jakarta Timur" {
		t.Fatalf("repository location label = %q, want normalized label", reader.locationLabel)
	}

	var payload profileLocationResponse
	if err := json.Unmarshal(response.Body.Bytes(), &payload); err != nil {
		t.Fatalf("decode location response: %v", err)
	}
	if payload.Data.LocationLabel != "Jakarta Timur" {
		t.Fatalf("location label = %q, want Jakarta Timur", payload.Data.LocationLabel)
	}
	if payload.Data.LocationCooldown.NextAvailableAt == nil ||
		!payload.Data.LocationCooldown.NextAvailableAt.Equal(next) {
		t.Fatalf("next available at = %v, want %v",
			payload.Data.LocationCooldown.NextAvailableAt, next)
	}
}

func TestSetProfileLocationReturnsCooldownStateWhenRestricted(t *testing.T) {
	now := time.Date(2026, 12, 17, 4, 0, 0, 0, time.UTC)
	next := now.Add(3 * 24 * time.Hour)
	changedAt := now.Add(-11 * 24 * time.Hour)
	reader := &profileReaderStub{
		locationState: domainprofile.ProfileLocationUpdate{
			LocationLabel: "Jakarta Timur",
			LocationCooldown: domainprofile.ProfileLocationCooldown{
				ServerNow:       now,
				LastChangedAt:   &changedAt,
				NextAvailableAt: &next,
				CanChange:       false,
			},
		},
		locationErr: domainprofile.ErrProfileLocationCooldownActive,
	}
	verifier := profileTokenVerifierStub{
		claims: token.Claims{
			Subject:         profileTestUserID,
			SessionFamilyID: "test-session-family",
		},
	}
	router := newProfileTestRouter(t, reader, verifier)

	request := httptest.NewRequest(
		http.MethodPatch,
		"/v1/profile/location",
		strings.NewReader(`{"location_label":"Bandung"}`),
	)
	request.Header.Set("Authorization", "Bearer valid-access-token")
	request.Header.Set("Content-Type", "application/json")
	response := httptest.NewRecorder()
	router.ServeHTTP(response, request)

	if response.Code != http.StatusTooManyRequests {
		t.Fatalf("status = %d, want %d; body=%s", response.Code, http.StatusTooManyRequests, response.Body.String())
	}
	var payload struct {
		Error string `json:"error"`
		Data  domainprofile.ProfileLocationUpdate `json:"data"`
	}
	if err := json.Unmarshal(response.Body.Bytes(), &payload); err != nil {
		t.Fatalf("decode cooldown response: %v", err)
	}
	if payload.Error != "profile_location_cooldown_active" {
		t.Fatalf("error = %q, want profile_location_cooldown_active", payload.Error)
	}
	if payload.Data.LocationLabel != "Jakarta Timur" ||
		payload.Data.LocationCooldown.NextAvailableAt == nil {
		t.Fatalf("cooldown response data = %+v, want current label and deadline", payload.Data)
	}
}
