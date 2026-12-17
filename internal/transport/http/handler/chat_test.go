package handler

import (
	"context"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	domainchat "FB/internal/domain/chat"
	"FB/internal/platform/security/token"

	"github.com/gin-gonic/gin"
)

const chatTestUserID = "11111111-1111-4111-8111-111111111111"

type chatServiceStub struct {
	userID string
	conversationID string
	clientMessageID string
	body string
	sendCalls int
	readUserID string
	readConversationID string
	readSequence int64
	requesterID string
	recipientID string
	connectionUserID string
	connectionID string
}

func (s *chatServiceStub) FindRecipients(context.Context, string, string) ([]domainchat.Recipient, error) { return nil, nil }
func (s *chatServiceStub) FindConnectionRecipients(context.Context, string, string) ([]domainchat.ConnectionCandidate, error) { return nil, nil }
func (s *chatServiceStub) CreateOrGetDirectConversation(context.Context, string, string) (domainchat.Conversation, error) { return domainchat.Conversation{}, nil }
func (s *chatServiceStub) ListConversations(context.Context, string, *domainchat.Cursor, int) ([]domainchat.Conversation, *domainchat.Cursor, error) { return nil, nil, nil }
func (s *chatServiceStub) ListMessages(context.Context, string, string, *domainchat.Cursor, int) ([]domainchat.Message, *domainchat.Cursor, error) { return nil, nil, nil }


func (s *chatServiceStub) RequestConnection(_ context.Context, requesterID, recipientID string) (domainchat.Connection, error) {
	s.requesterID, s.recipientID = requesterID, recipientID
	return domainchat.Connection{ID: "22222222-2222-4222-8222-222222222222", RequestedByUserID: requesterID, Status: "PENDING"}, nil
}
func (s *chatServiceStub) AcceptConnection(_ context.Context, userID, connectionID string) (domainchat.Connection, error) {
	s.connectionUserID, s.connectionID = userID, connectionID
	return domainchat.Connection{ID: connectionID, Status: "CONNECTED"}, nil
}
func (s *chatServiceStub) DeclineConnection(_ context.Context, userID, connectionID string) error {
	s.connectionUserID, s.connectionID = userID, connectionID
	return nil
}
func (s *chatServiceStub) DisconnectConnection(_ context.Context, userID, connectionID string) error {
	s.connectionUserID, s.connectionID = userID, connectionID
	return nil
}

func (s *chatServiceStub) SendMessage(_ context.Context, userID, conversationID, clientMessageID, body string) (domainchat.Message, error) {
	s.userID, s.conversationID, s.clientMessageID, s.body = userID, conversationID, clientMessageID, body
	s.sendCalls++
	return domainchat.Message{
		ID: "33333333-3333-4333-8333-333333333333",
		ConversationID: conversationID,
		SenderID: userID,
		Body: body,
		Sequence: 1,
		CreatedAt: time.Date(2026, 12, 17, 8, 0, 0, 0, time.UTC),
	}, nil
}
func (s *chatServiceStub) MarkConversationRead(_ context.Context, userID, conversationID string, throughSequence int64) error {
	s.readUserID = userID
	s.readConversationID = conversationID
	s.readSequence = throughSequence
	return nil
}

type chatVerifierStub struct{}
func (chatVerifierStub) Verify(raw string) (token.Claims, error) {
	if raw != "valid" { return token.Claims{}, token.ErrInvalidAccessToken }
	return token.Claims{Subject: chatTestUserID, SessionFamilyID: "chat-test-session"}, nil
}

func newChatEngine(t *testing.T, service chatService) *gin.Engine {
	t.Helper()
	gin.SetMode(gin.TestMode)
	chatHandler, err := NewChatHandler(service, chatVerifierStub{}, nil)
	if err != nil { t.Fatalf("NewChatHandler() error = %v", err) }
	engine := gin.New()
	chatHandler.RegisterRoutes(engine)
	return engine
}

func TestChatRequiresAuthentication(t *testing.T) {
	service := &chatServiceStub{}
	engine := newChatEngine(t, service)
	response := httptest.NewRecorder()
	request := httptest.NewRequest(http.MethodGet, "/v1/chat/recipients?q=ro", nil)
	engine.ServeHTTP(response, request)
	if response.Code != http.StatusUnauthorized {
		t.Fatalf("status = %d, want %d", response.Code, http.StatusUnauthorized)
	}
}

func TestSendChatMessageUsesAuthenticatedPrincipal(t *testing.T) {
	service := &chatServiceStub{}
	engine := newChatEngine(t, service)
	conversationID := "22222222-2222-4222-8222-222222222222"
	response := httptest.NewRecorder()
	request := httptest.NewRequest(
		http.MethodPost,
		"/v1/chat/conversations/"+conversationID+"/messages",
		strings.NewReader("{\"client_message_id\":\"client-msg-123\",\"body\":\"hello\"}"),
	)
	request.Header.Set("Authorization", "Bearer valid")
	request.Header.Set("Content-Type", "application/json")
	engine.ServeHTTP(response, request)

	if response.Code != http.StatusCreated {
		t.Fatalf("status = %d body=%s, want %d", response.Code, response.Body.String(), http.StatusCreated)
	}
	if service.userID != chatTestUserID {
		t.Fatalf("sender = %q, want authenticated principal %q", service.userID, chatTestUserID)
	}
	if service.conversationID != conversationID || service.clientMessageID != "client-msg-123" || service.body != "hello" {
		t.Fatalf("unexpected service arguments: %#v", service)
	}
}

func TestSendChatMessageRejectsSenderOverride(t *testing.T) {
	service := &chatServiceStub{}
	engine := newChatEngine(t, service)
	response := httptest.NewRecorder()
	request := httptest.NewRequest(
		http.MethodPost,
		"/v1/chat/conversations/22222222-2222-4222-8222-222222222222/messages",
		strings.NewReader("{\"client_message_id\":\"client-msg-123\",\"body\":\"hello\",\"sender_id\":\"33333333-3333-4333-8333-333333333333\"}"),
	)
	request.Header.Set("Authorization", "Bearer valid")
	request.Header.Set("Content-Type", "application/json")
	engine.ServeHTTP(response, request)
	if response.Code != http.StatusBadRequest {
		t.Fatalf("status = %d, want %d", response.Code, http.StatusBadRequest)
	}
	if service.sendCalls != 0 { t.Fatalf("service calls = %d, want 0", service.sendCalls) }
}


func TestMarkChatConversationReadUsesAuthenticatedPrincipalAndDeliveredSequence(t *testing.T) {
	service := &chatServiceStub{}
	engine := newChatEngine(t, service)
	conversationID := "22222222-2222-4222-8222-222222222222"

	response := httptest.NewRecorder()
	request := httptest.NewRequest(
		http.MethodPost,
		"/v1/chat/conversations/"+conversationID+"/read",
		strings.NewReader("{\"through_sequence\":17}"),
	)
	request.Header.Set("Authorization", "Bearer valid")
	request.Header.Set("Content-Type", "application/json")
	engine.ServeHTTP(response, request)

	if response.Code != http.StatusNoContent {
		t.Fatalf("status = %d body=%s, want %d", response.Code, response.Body.String(), http.StatusNoContent)
	}
	if service.readUserID != chatTestUserID {
		t.Fatalf("reader = %q, want authenticated principal %q", service.readUserID, chatTestUserID)
	}
	if service.readConversationID != conversationID || service.readSequence != 17 {
		t.Fatalf("unexpected read arguments: conversation=%q sequence=%d", service.readConversationID, service.readSequence)
	}
}

func TestRequestConnectionUsesAuthenticatedPrincipal(t *testing.T) {
	service := &chatServiceStub{}
	engine := newChatEngine(t, service)
	response := httptest.NewRecorder()
	request := httptest.NewRequest(
		http.MethodPost,
		"/v1/connections/requests",
		strings.NewReader("{\"recipient_id\":\"22222222-2222-4222-8222-222222222222\"}"),
	)
	request.Header.Set("Authorization", "Bearer valid")
	request.Header.Set("Content-Type", "application/json")
	engine.ServeHTTP(response, request)
	if response.Code != http.StatusCreated {
		t.Fatalf("status = %d body=%s, want %d", response.Code, response.Body.String(), http.StatusCreated)
	}
	if service.requesterID != chatTestUserID || service.recipientID != "22222222-2222-4222-8222-222222222222" {
		t.Fatalf("connection request IDs = (%q, %q)", service.requesterID, service.recipientID)
	}
}
