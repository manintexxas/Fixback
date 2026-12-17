package notification

import (
	"encoding/json"
	"testing"
)

func TestEventValidateRequiresStableRecipientAndIdempotencyKey(t *testing.T) {
	event := Event{
		RecipientUserID: "user-a",
		Type: EventPostLiked,
		Category: CategorySocial,
		ActorUserID: "user-b",
		IdempotencyKey: "post-like:post-1:user-b",
	}
	if err := event.Validate(); err != nil {
		t.Fatalf("valid social event: %v", err)
	}

	event.IdempotencyKey = " "
	if err := event.Validate(); err != ErrInvalidEvent {
		t.Fatalf("empty idempotency key error = %v, want ErrInvalidEvent", err)
	}
}

func TestEventValidateRejectsSelfSocialAndActorSystemEvents(t *testing.T) {
	self := Event{
		RecipientUserID: "user-a",
		ActorUserID: "user-a",
		Type: EventPostLiked,
		Category: CategorySocial,
		IdempotencyKey: "self-like",
	}
	if err := self.Validate(); err != ErrInvalidEvent {
		t.Fatalf("self social event error = %v, want ErrInvalidEvent", err)
	}

	system := Event{
		RecipientUserID: "user-a",
		ActorUserID: "user-b",
		Type: EventUsernameChanged,
		Category: CategorySystem,
		IdempotencyKey: "username-change-1",
	}
	if err := system.Validate(); err != ErrInvalidEvent {
		t.Fatalf("system actor error = %v, want ErrInvalidEvent", err)
	}
}

func TestEventValidateRequiresObjectPayload(t *testing.T) {
	event := Event{
		RecipientUserID: "user-a",
		Type: EventPostPublished,
		Category: CategorySystem,
		IdempotencyKey: "post-published-1",
		Payload: json.RawMessage(`["not","an","object"]`),
	}
	if err := event.Validate(); err != ErrInvalidEvent {
		t.Fatalf("array payload error = %v, want ErrInvalidEvent", err)
	}

	event.Payload = json.RawMessage(`{"status":"PUBLISHED"}`)
	if err := event.Validate(); err != nil {
		t.Fatalf("object payload: %v", err)
	}
}

func TestSupportedEventsIncludeSocialAndSystemCategories(t *testing.T) {
	for _, eventType := range []EventType{
		EventConnectionRequested, EventConnectionAccepted,
		EventPostLiked, EventPostCommented, EventPostShared, EventMentioned,
		EventPostPublished, EventPostUploadFailed, EventUsernameChanged,
		EventUsernameChangeAvailable, EventPasswordChanged,
		EventProfileUpdated, EventProfilePhotoUpdated,
		EventProfileLocationUpdated, EventEXPRewarded,
	} {
		if !Supported(eventType) {
			t.Errorf("Supported(%q) = false", eventType)
		}
	}
	if Supported(EventType("UNKNOWN")) {
		t.Fatal("unknown event must not be supported")
	}
}
