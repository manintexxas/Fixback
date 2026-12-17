package postgres

import (
	"testing"
	"strings"

	appNotification "FB/internal/application/notification"
	domainNotification "FB/internal/domain/notification"
)

func TestNotificationRepositoryInboxOwnershipReadStateAndIdempotency(t *testing.T) {
	fixture := newAuthPersistenceIntegrationFixture(t)
	recipientID, _, _ := fixture.createRegisteredUser(t)
	actorID, actorUsername, _ := fixture.createRegisteredUser(t)
	otherID, _, _ := fixture.createRegisteredUser(t)

	repository := NewNotificationRepository(fixture.pool)
	service, err := appNotification.NewService(repository)
	if err != nil { t.Fatal(err) }

	event := domainNotification.Event{
		RecipientUserID: recipientID,
		ActorUserID: actorID,
		Type: domainNotification.EventPostLiked,
		Category: domainNotification.CategorySocial,
		ResourceType: "POST",
		ResourceID: "post-123",
		IdempotencyKey: "post-liked:post-123:" + actorID,
	}
	if err := service.Publish(fixture.ctx, event); err != nil { t.Fatalf("publish: %v", err) }
	if err := service.Publish(fixture.ctx, event); err != nil { t.Fatalf("publish duplicate: %v", err) }

	inbox, err := service.List(fixture.ctx, recipientID, 20)
	if err != nil { t.Fatalf("list recipient inbox: %v", err) }
	if len(inbox.Items) != 1 || inbox.UnreadCount != 1 {
		t.Fatalf("recipient inbox items=%d unread=%d, want 1/1", len(inbox.Items), inbox.UnreadCount)
	}
	item := inbox.Items[0]
	if item.ActorUsername == nil || *item.ActorUsername != actorUsername ||
		item.ActorUserID == nil || *item.ActorUserID != actorID ||
		item.ResourceID == nil || *item.ResourceID != "post-123" {
		t.Fatalf("notification actor/resource = %+v", item)
	}

	otherInbox, err := service.List(fixture.ctx, otherID, 20)
	if err != nil { t.Fatalf("list other inbox: %v", err) }
	if len(otherInbox.Items) != 0 || otherInbox.UnreadCount != 0 {
		t.Fatalf("other inbox = %+v, want empty", otherInbox)
	}

	if err := service.MarkRead(fixture.ctx, otherID, item.ID); err != domainNotification.ErrNotificationNotFound {
		t.Fatalf("cross-account mark read error=%v, want not found", err)
	}
	if err := service.MarkRead(fixture.ctx, recipientID, item.ID); err != nil {
		t.Fatalf("recipient mark read: %v", err)
	}
	readInbox, err := service.List(fixture.ctx, recipientID, 20)
	if err != nil { t.Fatal(err) }
	if readInbox.UnreadCount != 0 || readInbox.Items[0].ReadAt == nil {
		t.Fatalf("read inbox = %+v, want readAt and zero unread", readInbox)
	}

	if err := service.Publish(fixture.ctx, domainNotification.Event{
		RecipientUserID: recipientID,
		Type: domainNotification.EventProfileLocationUpdated,
		Category: domainNotification.CategorySystem,
		IdempotencyKey: "profile-location:fixture-1",
	}); err != nil { t.Fatalf("publish system event: %v", err) }

	updated, err := service.MarkAllRead(fixture.ctx, recipientID)
	if err != nil { t.Fatal(err) }
	if updated != 1 { t.Fatalf("mark all updated=%d, want 1", updated) }
	finalInbox, err := service.List(fixture.ctx, recipientID, 20)
	if err != nil { t.Fatal(err) }
	if finalInbox.UnreadCount != 0 { t.Fatalf("final unread=%d, want 0", finalInbox.UnreadCount) }
}


func TestNotificationRepositoryMaterializesUsernameCooldownReminderOnce(t *testing.T) {
	fixture := newAuthPersistenceIntegrationFixture(t)
	userID, _, _ := fixture.createRegisteredUser(t)
	repository := NewNotificationRepository(fixture.pool)
	service, err := appNotification.NewService(repository)
	if err != nil {
		t.Fatal(err)
	}

	if _, err := fixture.pool.Exec(fixture.ctx, `
UPDATE public.users
SET username_last_changed_at = clock_timestamp() - INTERVAL '336 hours'
WHERE id = $1::uuid
`, userID); err != nil {
		t.Fatalf("seed expired username cooldown: %v", err)
	}

	first, err := service.List(fixture.ctx, userID, 20)
	if err != nil {
		t.Fatalf("load Activity after username cooldown expiry: %v", err)
	}
	if len(first.Items) != 1 || first.Items[0].Type != domainNotification.EventUsernameChangeAvailable ||
		first.UnreadCount != 1 {
		t.Fatalf("first inbox = %+v, want one unread cooldown reminder", first)
	}
	if first.Items[0].Payload == nil || !strings.Contains(string(first.Items[0].Payload), "available_at") {
		t.Fatalf("cooldown reminder payload = %s, want available_at", first.Items[0].Payload)
	}

	second, err := service.List(fixture.ctx, userID, 20)
	if err != nil {
		t.Fatalf("reload Activity after cooldown reminder: %v", err)
	}
	if len(second.Items) != 1 || second.UnreadCount != 1 ||
		second.Items[0].ID != first.Items[0].ID {
		t.Fatalf("second inbox = %+v, want same single reminder", second)
	}
}

func TestNotificationFixtureCleanupRemovesOnlyOwnedFixtureNotifications(t *testing.T) {
	fixture := newAuthPersistenceIntegrationFixture(t)
	ownerID, _, _ := fixture.createRegisteredUser(t)
	repository := NewNotificationRepository(fixture.pool)
	service, err := appNotification.NewService(repository)
	if err != nil { t.Fatal(err) }

	var runID string
	if err := fixture.pool.QueryRow(fixture.ctx, `
INSERT INTO public.user_experience_fixture_runs(created_by_user_id, scenario)
VALUES ($1::uuid, 'PHOTO_POST')
RETURNING id::text
`, ownerID).Scan(&runID); err != nil {
		t.Fatalf("create fixture run: %v", err)
	}

	if err := service.Publish(fixture.ctx, domainNotification.Event{
		RecipientUserID: ownerID,
		Type: domainNotification.EventPostPublished,
		Category: domainNotification.CategorySystem,
		IdempotencyKey: "fixture-post-published-1",
		FixtureRunID: runID,
	}); err != nil { t.Fatalf("publish fixture notification: %v", err) }
	if err := service.Publish(fixture.ctx, domainNotification.Event{
		RecipientUserID: ownerID,
		Type: domainNotification.EventProfileUpdated,
		Category: domainNotification.CategorySystem,
		IdempotencyKey: "persistent-profile-update-1",
	}); err != nil { t.Fatalf("publish persistent notification: %v", err) }

	tag, err := fixture.pool.Exec(fixture.ctx, `
DELETE FROM public.user_experience_fixture_runs
WHERE id = $1::uuid AND created_by_user_id = $2::uuid
`, runID, ownerID)
	if err != nil { t.Fatalf("cleanup fixture: %v", err) }
	if tag.RowsAffected() != 1 { t.Fatalf("cleanup rows=%d, want 1", tag.RowsAffected()) }

	inbox, err := service.List(fixture.ctx, ownerID, 20)
	if err != nil { t.Fatal(err) }
	if len(inbox.Items) != 1 || inbox.Items[0].Type != domainNotification.EventProfileUpdated {
		t.Fatalf("after fixture cleanup inbox=%+v, want persistent event only", inbox.Items)
	}
}

