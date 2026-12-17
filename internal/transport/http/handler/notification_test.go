package handler

import (
	"context"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	domainNotification "FB/internal/domain/notification"
	"FB/internal/platform/security/token"

	"github.com/gin-gonic/gin"
)

const notificationTestUserID = "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa"

type notificationServiceStub struct {
	inbox domainNotification.Inbox
	markedUser string
	markedID string
	markedAllUser string
}
func (s *notificationServiceStub) List(context.Context, string, int) (domainNotification.Inbox, error) {
	return s.inbox, nil
}
func (s *notificationServiceStub) MarkRead(_ context.Context, userID, id string) error {
	s.markedUser, s.markedID = userID, id
	return nil
}
func (s *notificationServiceStub) MarkAllRead(_ context.Context, userID string) (int64, error) {
	s.markedAllUser = userID
	return 2, nil
}

type notificationVerifierStub struct{}
func (notificationVerifierStub) Verify(raw string) (token.Claims, error) {
	if raw != "valid" { return token.Claims{}, token.ErrInvalidAccessToken }
	return token.Claims{Subject: notificationTestUserID, SessionFamilyID: "notification-test"}, nil
}

func newNotificationHandlerForTest(t *testing.T, service notificationService) *gin.Engine {
	t.Helper()
	gin.SetMode(gin.TestMode)
	handler, err := NewNotificationHandler(service, notificationVerifierStub{}, nil)
	if err != nil { t.Fatal(err) }
	engine := gin.New()
	handler.RegisterRoutes(engine)
	return engine
}

func TestNotificationInboxRequiresAuthentication(t *testing.T) {
	service := &notificationServiceStub{}
	engine := newNotificationHandlerForTest(t, service)
	response := httptest.NewRecorder()
	engine.ServeHTTP(response, httptest.NewRequest(http.MethodGet, "/v1/notifications", nil))
	if response.Code != http.StatusUnauthorized {
		t.Fatalf("status=%d, want 401", response.Code)
	}
}

func TestNotificationInboxReturnsAuthenticatedAccountData(t *testing.T) {
	readAt := time.Date(2026, 12, 17, 8, 0, 0, 0, time.UTC)
	service := &notificationServiceStub{inbox: domainNotification.Inbox{
		Items: []domainNotification.Notification{{
			ID: "notification-1",
			Type: domainNotification.EventUsernameChanged,
			Category: domainNotification.CategorySystem,
			CreatedAt: readAt,
			ReadAt: nil,
		}},
		UnreadCount: 1,
	}}
	engine := newNotificationHandlerForTest(t, service)
	request := httptest.NewRequest(http.MethodGet, "/v1/notifications?limit=10", nil)
	request.Header.Set("Authorization", "Bearer valid")
	response := httptest.NewRecorder()
	engine.ServeHTTP(response, request)

	if response.Code != http.StatusOK {
		t.Fatalf("status=%d body=%s, want 200", response.Code, response.Body.String())
	}
	for _, expected := range []string{"notification-1", "USERNAME_CHANGED", "unread_count"} {
		if !strings.Contains(response.Body.String(), expected) {
			t.Fatalf("response=%s missing %q", response.Body.String(), expected)
		}
	}
}

func TestNotificationInboxRejectsInvalidLimit(t *testing.T) {
	engine := newNotificationHandlerForTest(t, &notificationServiceStub{})
	request := httptest.NewRequest(http.MethodGet, "/v1/notifications?limit=100", nil)
	request.Header.Set("Authorization", "Bearer valid")
	response := httptest.NewRecorder()
	engine.ServeHTTP(response, request)
	if response.Code != http.StatusBadRequest {
		t.Fatalf("status=%d, want 400", response.Code)
	}
}

func TestNotificationReadRoutesUseAuthenticatedPrincipal(t *testing.T) {
	service := &notificationServiceStub{}
	engine := newNotificationHandlerForTest(t, service)

	readRequest := httptest.NewRequest(http.MethodPatch, "/v1/notifications/notification-1/read", nil)
	readRequest.Header.Set("Authorization", "Bearer valid")
	readResponse := httptest.NewRecorder()
	engine.ServeHTTP(readResponse, readRequest)
	if readResponse.Code != http.StatusOK || service.markedUser != notificationTestUserID || service.markedID != "notification-1" {
		t.Fatalf("read status=%d owner=%q id=%q", readResponse.Code, service.markedUser, service.markedID)
	}

	allRequest := httptest.NewRequest(http.MethodPatch, "/v1/notifications/read-all", nil)
	allRequest.Header.Set("Authorization", "Bearer valid")
	allResponse := httptest.NewRecorder()
	engine.ServeHTTP(allResponse, allRequest)
	if allResponse.Code != http.StatusOK || service.markedAllUser != notificationTestUserID ||
		!strings.Contains(allResponse.Body.String(), `"updated":2`) {
		t.Fatalf("read-all status=%d body=%s owner=%q", allResponse.Code, allResponse.Body.String(), service.markedAllUser)
	}
}
