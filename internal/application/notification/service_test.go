package notification

import (
	"context"
	"testing"

	domainNotification "FB/internal/domain/notification"
)

type repositoryStub struct {
	published []domainNotification.Event
	inbox domainNotification.Inbox
	markedUser string
	markedID string
	markedAllUser string
	markedAllCount int64
}

func (r *repositoryStub) Publish(_ context.Context, event domainNotification.Event) error {
	r.published = append(r.published, event)
	return nil
}
func (r *repositoryStub) List(_ context.Context, _ string, _ int) (domainNotification.Inbox, error) {
	return r.inbox, nil
}
func (r *repositoryStub) MarkRead(_ context.Context, userID, notificationID string) error {
	r.markedUser, r.markedID = userID, notificationID
	return nil
}
func (r *repositoryStub) MarkAllRead(_ context.Context, userID string) (int64, error) {
	r.markedAllUser = userID
	return r.markedAllCount, nil
}

func TestServicePublishValidatesEvents(t *testing.T) {
	repository := &repositoryStub{}
	service, err := NewService(repository)
	if err != nil { t.Fatal(err) }

	err = service.Publish(context.Background(), domainNotification.Event{
		RecipientUserID: "recipient",
		Type: domainNotification.EventUsernameChanged,
		Category: domainNotification.CategorySystem,
		IdempotencyKey: "username-change-1",
	})
	if err != nil { t.Fatalf("publish valid event: %v", err) }
	if len(repository.published) != 1 { t.Fatalf("published=%d, want 1", len(repository.published)) }

	err = service.Publish(context.Background(), domainNotification.Event{
		RecipientUserID: "recipient",
		Type: domainNotification.EventPostLiked,
		Category: domainNotification.CategorySocial,
		ActorUserID: "recipient",
		IdempotencyKey: "self-like",
	})
	if err != domainNotification.ErrInvalidEvent { t.Fatalf("invalid event error=%v", err) }
	if len(repository.published) != 1 { t.Fatalf("invalid event reached repository") }
}

func TestServiceNormalizesListLimit(t *testing.T) {
	repository := &repositoryStub{}
	service, err := NewService(repository)
	if err != nil { t.Fatal(err) }
	if _, err := service.List(context.Background(), "user", 0); err != nil { t.Fatal(err) }
	if _, err := service.List(context.Background(), "user", 500); err != nil { t.Fatal(err) }
	if _, err := service.List(context.Background(), "", 20); err != domainNotification.ErrInvalidEvent {
		t.Fatalf("empty user error=%v", err)
	}
}

func TestServiceReadOperationsUseAuthenticatedOwner(t *testing.T) {
	repository := &repositoryStub{markedAllCount: 4}
	service, err := NewService(repository)
	if err != nil { t.Fatal(err) }

	if err := service.MarkRead(context.Background(), "user-a", "notification-1"); err != nil { t.Fatal(err) }
	if repository.markedUser != "user-a" || repository.markedID != "notification-1" {
		t.Fatalf("mark read forwarded %q/%q", repository.markedUser, repository.markedID)
	}
	count, err := service.MarkAllRead(context.Background(), "user-a")
	if err != nil { t.Fatal(err) }
	if count != 4 || repository.markedAllUser != "user-a" {
		t.Fatalf("mark all result=%d owner=%q", count, repository.markedAllUser)
	}
}
