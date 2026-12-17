package chat

import (
	"context"
	"testing"
	"time"

	domainchat "FB/internal/domain/chat"
)

const (
	testUserOne = "11111111-1111-4111-8111-111111111111"
	testUserTwo = "22222222-2222-4222-8222-222222222222"
)

type repositoryStub struct {
	recipientQuery string
	createdBy string
	createdParticipant string
	listConversationLimit int
	listMessageLimit int
	messageSender string
	messageID string
	messageBody string
}

func (r *repositoryStub) FindRecipients(_ context.Context, _ string, query string, _ int) ([]domainchat.Recipient, error) {
	r.recipientQuery = query
	return nil, nil
}
func (r *repositoryStub) CreateOrGetDirectConversation(_ context.Context, userID, participantID string) (domainchat.Conversation, error) {
	r.createdBy, r.createdParticipant = userID, participantID
	return domainchat.Conversation{}, nil
}
func (r *repositoryStub) ListConversations(_ context.Context, _ string, _ *domainchat.Cursor, limit int) ([]domainchat.Conversation, *domainchat.Cursor, error) {
	r.listConversationLimit = limit
	return nil, nil, nil
}
func (r *repositoryStub) ListMessages(_ context.Context, _ string, _ string, _ *domainchat.Cursor, limit int) ([]domainchat.Message, *domainchat.Cursor, error) {
	r.listMessageLimit = limit
	return nil, nil, nil
}
func (r *repositoryStub) SendMessage(_ context.Context, userID, _ string, clientMessageID, body string) (domainchat.Message, error) {
	r.messageSender, r.messageID, r.messageBody = userID, clientMessageID, body
	return domainchat.Message{}, nil
}
func (r *repositoryStub) MarkConversationRead(context.Context, string, string) error { return nil }

func newTestService(t *testing.T, repository *repositoryStub) *Service {
	t.Helper()
	service, err := NewService(repository)
	if err != nil { t.Fatalf("NewService() error = %v", err) }
	return service
}

func TestCreateConversationUsesUserUUIDsAndRejectsSelf(t *testing.T) {
	repository := &repositoryStub{}
	service := newTestService(t, repository)
	if _, err := service.CreateOrGetDirectConversation(context.Background(), testUserOne, testUserTwo); err != nil {
		t.Fatalf("CreateOrGetDirectConversation() error = %v", err)
	}
	if repository.createdBy != testUserOne || repository.createdParticipant != testUserTwo {
		t.Fatalf("repository IDs = (%q, %q)", repository.createdBy, repository.createdParticipant)
	}
	if _, err := service.CreateOrGetDirectConversation(context.Background(), testUserOne, testUserOne); err != domainchat.ErrSelfConversation {
		t.Fatalf("self-conversation error = %v", err)
	}
}

func TestSendMessageNormalizesAndUsesAuthenticatedUserID(t *testing.T) {
	repository := &repositoryStub{}
	service := newTestService(t, repository)
	_, err := service.SendMessage(context.Background(), testUserOne, testUserTwo, "  client-message-123  ", "  Halo FIXBACK  ")
	if err != nil { t.Fatalf("SendMessage() error = %v", err) }
	if repository.messageSender != testUserOne { t.Fatalf("sender ID = %q", repository.messageSender) }
	if repository.messageID != "client-message-123" { t.Fatalf("client message ID = %q", repository.messageID) }
	if repository.messageBody != "Halo FIXBACK" { t.Fatalf("body = %q", repository.messageBody) }
}

func TestListMethodsClampPageSize(t *testing.T) {
	repository := &repositoryStub{}
	service := newTestService(t, repository)
	if _, _, err := service.ListConversations(context.Background(), testUserOne, nil, 999); err != nil {
		t.Fatalf("ListConversations() error = %v", err)
	}
	if repository.listConversationLimit != domainchat.MaximumPageSize {
		t.Fatalf("conversation limit = %d", repository.listConversationLimit)
	}
	cursor := &domainchat.Cursor{At: time.Now().UTC(), ID: testUserTwo}
	if _, _, err := service.ListMessages(context.Background(), testUserOne, testUserTwo, cursor, 2); err != nil {
		t.Fatalf("ListMessages() error = %v", err)
	}
	if repository.listMessageLimit != 2 { t.Fatalf("message limit = %d", repository.listMessageLimit) }
}
