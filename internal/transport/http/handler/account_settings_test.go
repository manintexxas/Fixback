package handler

import (
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	appauth "FB/internal/application/auth"
	"FB/internal/platform/security/token"

	"github.com/gin-gonic/gin"
)

const accountSettingsTestUserID = "bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb"

type accountSettingsWorkflowStub struct {
	usernameState appauth.AccountSettingsUsernameState
	userID string
	username string
	currentPassword string
	newPassword string
}

func (s *accountSettingsWorkflowStub) GetUsernameState(
	_ context.Context,
	userID string,
) (appauth.AccountSettingsUsernameState, error) {
	s.userID = userID
	return s.usernameState, nil
}

func (s *accountSettingsWorkflowStub) ChangeUsername(
	_ context.Context,
	userID string,
	username string,
) (appauth.AccountSettingsUsernameState, error) {
	s.userID = userID
	s.username = username
	return appauth.AccountSettingsUsernameState{
		Username: username,
		ServerNow: time.Date(2026, 12, 17, 0, 0, 0, 0, time.UTC),
		CanChange: false,
	}, nil
}

func (s *accountSettingsWorkflowStub) ChangePassword(
	_ context.Context,
	userID string,
	currentPassword string,
	newPassword string,
) error {
	s.userID = userID
	s.currentPassword = currentPassword
	s.newPassword = newPassword
	return nil
}

type accountSettingsVerifierStub struct {
	claims token.Claims
	err error
}

func (s accountSettingsVerifierStub) Verify(string) (token.Claims, error) {
	return s.claims, s.err
}

func newAccountSettingsTestRouter(
	t *testing.T,
	workflow accountSettingsWorkflow,
	verifier accountSettingsVerifierStub,
) *gin.Engine {
	t.Helper()
	gin.SetMode(gin.TestMode)
	handler, err := NewAccountSettingsHandler(workflow, verifier, nil, 2*time.Second)
	if err != nil {
		t.Fatalf("NewAccountSettingsHandler() error = %v", err)
	}
	router := gin.New()
	handler.RegisterRoutes(router)
	return router
}

func TestAccountSettingsHandlerUsesAuthenticatedPrincipalForUsernameState(t *testing.T) {
	now := time.Date(2026, 12, 17, 0, 0, 0, 0, time.UTC)
	next := now.Add(7 * 24 * time.Hour)
	workflow := &accountSettingsWorkflowStub{
		usernameState: appauth.AccountSettingsUsernameState{
			Username: "endruw",
			ServerNow: now,
			NextAvailableAt: &next,
			CanChange: false,
		},
	}
	router := newAccountSettingsTestRouter(t, workflow, accountSettingsVerifierStub{
		claims: token.Claims{
			Subject: accountSettingsTestUserID,
			SessionFamilyID: "settings-test-session",
		},
	})

	request := httptest.NewRequest(http.MethodGet, "/v1/account/username", nil)
	request.Header.Set("Authorization", "Bearer valid-access-token")
	response := httptest.NewRecorder()
	router.ServeHTTP(response, request)

	if response.Code != http.StatusOK {
		t.Fatalf("status = %d, want %d; body=%s", response.Code, http.StatusOK, response.Body.String())
	}
	if workflow.userID != accountSettingsTestUserID {
		t.Fatalf("workflow user ID = %q, want authenticated principal", workflow.userID)
	}
	var payload struct {
		Data appauth.AccountSettingsUsernameState `json:"data"`
	}
	if err := json.Unmarshal(response.Body.Bytes(), &payload); err != nil {
		t.Fatalf("decode response: %v", err)
	}
	if payload.Data.Username != "endruw" || payload.Data.CanChange {
		t.Fatalf("username state = %#v", payload.Data)
	}
}

func TestAccountSettingsHandlerChangesPasswordForAuthenticatedPrincipal(t *testing.T) {
	workflow := &accountSettingsWorkflowStub{}
	router := newAccountSettingsTestRouter(t, workflow, accountSettingsVerifierStub{
		claims: token.Claims{
			Subject: accountSettingsTestUserID,
			SessionFamilyID: "settings-test-session",
		},
	})

	request := httptest.NewRequest(
		http.MethodPatch,
		"/v1/account/password",
		strings.NewReader(`{"current_password":"current-value","new_password":"new-value"}`),
	)
	request.Header.Set("Authorization", "Bearer valid-access-token")
	request.Header.Set("Content-Type", "application/json")
	response := httptest.NewRecorder()
	router.ServeHTTP(response, request)

	if response.Code != http.StatusOK {
		t.Fatalf("status = %d, want %d; body=%s", response.Code, http.StatusOK, response.Body.String())
	}
	if workflow.userID != accountSettingsTestUserID {
		t.Fatalf("workflow user ID = %q, want authenticated principal", workflow.userID)
	}
	if workflow.currentPassword != "current-value" || workflow.newPassword != "new-value" {
		t.Fatalf("workflow password fields were not forwarded unchanged")
	}
}

func TestAccountSettingsHandlerRejectsMissingAuthentication(t *testing.T) {
	workflow := &accountSettingsWorkflowStub{}
	router := newAccountSettingsTestRouter(t, workflow, accountSettingsVerifierStub{
		err: token.ErrInvalidAccessToken,
	})

	request := httptest.NewRequest(http.MethodGet, "/v1/account/username", nil)
	response := httptest.NewRecorder()
	router.ServeHTTP(response, request)

	if response.Code != http.StatusUnauthorized {
		t.Fatalf("status = %d, want %d", response.Code, http.StatusUnauthorized)
	}
	if workflow.userID != "" {
		t.Fatal("workflow must not run without a verified access token")
	}
}
