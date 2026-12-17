package notification

import (
	"encoding/json"
	"errors"
	"strings"
	"time"
)

type EventType string

const (
	EventConnectionRequested    EventType = "CONNECTION_REQUESTED"
	EventConnectionAccepted     EventType = "CONNECTION_ACCEPTED"
	EventPostLiked              EventType = "POST_LIKED"
	EventPostCommented           EventType = "POST_COMMENTED"
	EventPostShared              EventType = "POST_SHARED"
	EventMentioned               EventType = "MENTIONED"
	EventMessageReceived         EventType = "MESSAGE_RECEIVED"
	EventPostPublished           EventType = "POST_PUBLISHED"
	EventPostUploadFailed        EventType = "POST_UPLOAD_FAILED"
	EventUsernameChanged         EventType = "USERNAME_CHANGED"
	EventUsernameChangeAvailable EventType = "USERNAME_CHANGE_AVAILABLE"
	EventPasswordChanged         EventType = "PASSWORD_CHANGED"
	EventProfileUpdated          EventType = "PROFILE_UPDATED"
	EventProfilePhotoUpdated     EventType = "PROFILE_PHOTO_UPDATED"
	EventProfileLocationUpdated  EventType = "PROFILE_LOCATION_UPDATED"
	EventEXPRewarded              EventType = "EXP_REWARDED"
)

type Category string

const (
	CategorySocial Category = "SOCIAL"
	CategorySystem Category = "SYSTEM"
)

var (
	ErrInvalidEvent       = errors.New("invalid notification event")
	ErrNotificationNotFound = errors.New("notification not found")
)

type Event struct {
	RecipientUserID string
	ActorUserID     string
	Type            EventType
	Category        Category
	ResourceType    string
	ResourceID      string
	IdempotencyKey  string
	Payload         json.RawMessage
	FixtureRunID    string
}

type Notification struct {
	ID              string          `json:"id"`
	Type            EventType       `json:"event_type"`
	Category        Category        `json:"category"`
	ActorUserID     *string         `json:"actor_user_id,omitempty"`
	ActorUsername   *string         `json:"actor_username,omitempty"`
	ResourceType    *string         `json:"resource_type,omitempty"`
	ResourceID      *string         `json:"resource_id,omitempty"`
	Payload         json.RawMessage `json:"payload"`
	CreatedAt       time.Time       `json:"created_at"`
	ReadAt          *time.Time      `json:"read_at"`
}

type Inbox struct {
	Items       []Notification `json:"items"`
	UnreadCount int            `json:"unread_count"`
}

func (e Event) Validate() error {
	if strings.TrimSpace(e.RecipientUserID) == "" ||
		strings.TrimSpace(e.IdempotencyKey) == "" ||
		e.IdempotencyKey != strings.TrimSpace(e.IdempotencyKey) ||
		len(e.IdempotencyKey) > 220 ||
		!Supported(e.Type) {
		return ErrInvalidEvent
	}

	isSocial := e.Type == EventConnectionRequested ||
		e.Type == EventConnectionAccepted ||
		e.Type == EventPostLiked ||
		e.Type == EventPostCommented ||
		e.Type == EventPostShared ||
		e.Type == EventMentioned ||
		e.Type == EventMessageReceived

	if isSocial {
		if e.Category != CategorySocial ||
			strings.TrimSpace(e.ActorUserID) == "" ||
			strings.EqualFold(e.ActorUserID, e.RecipientUserID) {
			return ErrInvalidEvent
		}
	} else if e.Category != CategorySystem || strings.TrimSpace(e.ActorUserID) != "" {
		return ErrInvalidEvent
	}

	if len(e.Payload) > 16*1024 {
		return ErrInvalidEvent
	}
	if e.Payload != nil {
		var value map[string]any
		if err := json.Unmarshal(e.Payload, &value); err != nil || value == nil {
			return ErrInvalidEvent
		}
	}
	if len(e.ResourceType) > 48 || len(e.ResourceID) > 160 {
		return ErrInvalidEvent
	}
	if e.FixtureRunID != "" && strings.TrimSpace(e.FixtureRunID) != e.FixtureRunID {
		return ErrInvalidEvent
	}
	return nil
}

func Supported(eventType EventType) bool {
	switch eventType {
	case EventConnectionRequested,
		EventConnectionAccepted,
		EventPostLiked,
		EventPostCommented,
		EventPostShared,
		EventMentioned,
		EventMessageReceived,
		EventPostPublished,
		EventPostUploadFailed,
		EventUsernameChanged,
		EventUsernameChangeAvailable,
		EventPasswordChanged,
		EventProfileUpdated,
		EventProfilePhotoUpdated,
		EventProfileLocationUpdated,
		EventEXPRewarded:
		return true
	default:
		return false
	}
}
