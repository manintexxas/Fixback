package handler

import (
	"context"
	"encoding/json"
	"errors"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"FB/internal/domain/identity"
	"FB/internal/platform/security/token"
	httpmiddleware "FB/internal/transport/http/middleware"

	"github.com/gin-gonic/gin"
)

const profileTestUserID = "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa"

type profileReaderStub struct {
	account identity.User
	err     error
	userID  string
}

func (s *profileReaderStub) FindActiveByID(_ context.Context, userID string) (identity.User, error) {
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
		account: identity.User{
			ID:       profileTestUserID,
			Username: "endruw",
			Status:   identity.AccountStatusActive,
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
